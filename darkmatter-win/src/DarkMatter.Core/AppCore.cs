using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Renci.SshNet;
using DefaultKeyScanner = DarkMatter.Core.DefaultKeys;

namespace DarkMatter.Core
{
    /// <summary>
    /// State and business orchestration entry point. The shell talks to this class only through IAppCore.
    /// Ported from ../darkmatter-macos/Sources/DarkMatterKit/AppCore.swift (v1.1.6).
    /// </summary>
    public partial class AppCore : IAppCore
    {
        public event Action<CoreEvent> OnEvent;

        public string Version { get { return "1.2.2"; } }
        public bool SystemDark { get; private set; }
        public string LanIp { get; private set; }
        public string SshDirectory { get; private set; }
        public StateStore Store { get; private set; }
        public ISecretStore Secrets { get; private set; }

        public List<Host> Hosts = new List<Host>();
        public List<Tunnel> Tunnels = new List<Tunnel>();
        public List<KeyInfo> Keys = new List<KeyInfo>();
        public List<KeyInfo> DefaultKeys = new List<KeyInfo>();
        public List<IntranetService> Intranet = new List<IntranetService>();
        public Settings Settings = new Settings();

        private sealed class ControlSession
        {
            public string HostId;
            public SshClient Client;
            public long StartedAt;
        }

        private sealed class ConnectSession
        {
            public string Id;
            public HostFormData Draft;
            public string HostId;
            public string NewHostId;
            public bool IsNew;
            public bool Editing;
            public string Password;
            public string KeyId;
            public List<int> Steps;
            public string Phase;
            public HostKeyInfo TrustInfo;
            public int Attempt;
        }

        private sealed class PendingPrompt
        {
            public HostKeyPromptData Data;
            public HostKeyInfo Info;
            public string TunnelId;
            public string ConnectSessionId;
        }

        // Single state gate; all state reads/writes happen under it. Events are queued inside and raised outside.
        private readonly object gate = new object();
        private int gateDepth;
        private List<CoreEvent> outbox = new List<CoreEvent>();

        private readonly SSHService ssh = new SSHService();
        private readonly Dictionary<string, ControlSession> controls = new Dictionary<string, ControlSession>();
        private readonly Dictionary<string, ForwardedPortLocal> forwards = new Dictionary<string, ForwardedPortLocal>();
        private readonly Dictionary<string, int> gens = new Dictionary<string, int>();
        private readonly HashSet<string> busy = new HashSet<string>();
        private readonly HashSet<string> probing = new HashSet<string>();
        private readonly ProbeFailureTracker probeFailures = new ProbeFailureTracker();
        private readonly Dictionary<string, List<TunnelEvent>> eventLog = new Dictionary<string, List<TunnelEvent>>();
        private readonly Dictionary<string, long> sessionStart = new Dictionary<string, long>();
        private readonly Dictionary<string, long> lastActive = new Dictionary<string, long>();
        private readonly Dictionary<string, string> lastProbeConclusion = new Dictionary<string, string>();

        private bool networkOffline;
        private CancellationTokenSource networkGraceCts;
        private Timer ticker;
        private bool shuttingDown;
        private ConnectSession connectSession;
        private PendingPrompt pendingPrompt;
        private TaskCompletionSource<bool> promptWaiter;
        private int promptCounter;
        private string lastDefaultKeysSignature;

        public AppCore(string directory = null, ISecretStore secrets = null, string sshDirectory = null)
        {
            if (!string.IsNullOrEmpty(sshDirectory)) SshDirectory = sshDirectory;
            else
            {
                var env = Environment.GetEnvironmentVariable("DM_SSH_DIR");
                if (!string.IsNullOrEmpty(env)) SshDirectory = env;
                else
                {
                    var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
                    SshDirectory = Path.Combine(home, ".ssh");
                }
            }
            Store = new StateStore(directory);
            Secrets = secrets ?? new DpapiSecretStore();
            LanIp = "127.0.0.1";
            Load();
        }

        // ---------- locking / events ----------

        private void Locked(Action action)
        {
            List<CoreEvent> toRaise = null;
            lock (gate)
            {
                bool outer = gateDepth == 0;
                gateDepth++;
                try
                {
                    action();
                }
                finally
                {
                    gateDepth--;
                    if (outer && outbox.Count > 0)
                    {
                        toRaise = outbox;
                        outbox = new List<CoreEvent>();
                    }
                }
            }
            if (toRaise != null)
            {
                for (int i = 0; i < toRaise.Count; i++) RaiseNow(toRaise[i]);
            }
        }

        private void Emit(CoreEvent ev)
        {
            if (Monitor.IsEntered(gate)) outbox.Add(ev);
            else RaiseNow(ev);
        }

        private void RaiseNow(CoreEvent ev)
        {
            var h = OnEvent;
            if (h != null) h(ev);
        }

        protected void EmitState()
        {
            if (Monitor.IsEntered(gate)) Emit(new StateEvent { State = BuildSnapshotLocked() });
            else Locked(delegate { Emit(new StateEvent { State = BuildSnapshotLocked() }); });
        }

        protected void Toast(string text)
        {
            Emit(new ToastEvent { Text = text });
        }

        protected void Raise(CoreEvent ev)
        {
            Emit(ev);
        }

        // ---------- persistence ----------

        public void Load()
        {
            Locked(delegate
            {
                Store.EnsureDirectory();
                var st = Store.Load() ?? new PersistedState();
                st.Normalize();
                Hosts = st.Hosts.Select(delegate(Host h) { h.Up = false; return h; }).ToList();
                Tunnels = st.Tunnels.Select(delegate(Tunnel t)
                {
                    t.Status = "off";
                    t.Hb = 0;
                    t.Uptime = 0;
                    t.Retries = 0;
                    t.RetryIn = 0;
                    t.Ms = 0;
                    t.Probe = "pending";
                    t.Web = null;
                    t.LastError = null;
                    return t;
                }).ToList();
                Keys = st.Keys;
                Settings = st.Settings;
                Intranet = st.Intranet;
                DefaultKeys = DefaultKeyScanner.Scan(SshDirectory);
                lastDefaultKeysSignature = DefaultKeyScanner.Signature(SshDirectory);
                LanIp = NetUtil.LanIpAddress();
            });
        }

        public void Persist()
        {
            Locked(PersistLocked);
        }

        private void PersistLocked()
        {
            Store.Save(new PersistedState
            {
                Hosts = Hosts.Select(CloneHost).ToList(),
                Tunnels = Tunnels.Select(CloneTunnel).ToList(),
                Keys = Keys.Select(CloneKey).ToList(),
                Settings = CloneSettings(Settings),
                Intranet = Intranet.Select(CloneIntranet).ToList()
            });
        }

        // ---------- snapshot / clones ----------

        private static Host CloneHost(Host h)
        {
            return new Host
            {
                Id = h.Id,
                Name = h.Name,
                Addr = h.Addr,
                Port = h.Port,
                User = h.User,
                Auth = h.Auth,
                KeyId = h.KeyId,
                HostKeyFingerprint = h.HostKeyFingerprint,
                HostKeyType = h.HostKeyType,
                HostKeyData = h.HostKeyData,
                Up = h.Up
            };
        }

        private static Tunnel CloneTunnel(Tunnel t)
        {
            return new Tunnel
            {
                Id = t.Id,
                HostId = t.HostId,
                Name = t.Name ?? "",
                Rp = t.Rp,
                Lp = t.Lp,
                Rhost = t.Rhost,
                Lan = t.Lan,
                RetryEnabled = t.RetryEnabled,
                Status = t.Status,
                Probe = t.Probe,
                Web = t.Web == null ? null : new WebInfo { Title = t.Web.Title, Scheme = t.Web.Scheme, Status = t.Web.Status },
                Ms = t.Ms,
                Hb = t.Hb,
                Uptime = t.Uptime,
                Retries = t.Retries,
                RetryIn = t.RetryIn,
                Reconnected = t.Reconnected,
                LastUp = t.LastUp,
                LastError = t.LastError
            };
        }

        private static KeyInfo CloneKey(KeyInfo k)
        {
            return new KeyInfo
            {
                Id = k.Id,
                Name = k.Name,
                Bits = k.Bits,
                Origin = k.Origin,
                Date = k.Date,
                Fingerprint = k.Fingerprint,
                PublicKey = k.PublicKey,
                Path = k.Path
            };
        }

        private static Settings CloneSettings(Settings s)
        {
            return new Settings
            {
                ThemeMode = s.ThemeMode,
                HbSeconds = s.HbSeconds,
                DefaultLan = s.DefaultLan,
                AutoReconnect = s.AutoReconnect,
                IdleMinutes = s.IdleMinutes,
                IntranetEnabled = s.IntranetEnabled
            };
        }

        private static IntranetService CloneIntranet(IntranetService i)
        {
            return new IntranetService
            {
                Id = i.Id,
                Host = i.Host,
                Port = i.Port,
                Scheme = i.Scheme,
                Title = i.Title,
                Name = i.Name ?? "",
                SourceHostId = i.SourceHostId ?? "",
                SourceTunnelId = i.SourceTunnelId ?? ""
            };
        }

        private Snapshot BuildSnapshotLocked()
        {
            var meta = new Meta
            {
                Version = Version,
                LanIp = LanIp,
                Platform = "Windows",
                HostCount = Hosts.Count,
                TunnelCount = Tunnels.Count,
                KeyCount = Keys.Count + DefaultKeys.Count
            };
            return new Snapshot
            {
                Hosts = Hosts.Select(CloneHost).ToList(),
                Tunnels = Tunnels.Select(CloneTunnel).ToList(),
                Keys = Keys.Select(CloneKey).ToList(),
                Settings = CloneSettings(Settings),
                Meta = meta,
                DefaultKeys = DefaultKeys.Select(CloneKey).ToList(),
                Sessions = BuildSessionsLocked(),
                Events = BuildEventsLocked(),
                Intranet = Intranet.Select(CloneIntranet).ToList()
            };
        }

        private List<SessionInfo> BuildSessionsLocked()
        {
            long now = NowMs();
            var outList = new List<SessionInfo>();
            foreach (var kv in controls)
            {
                var sess = kv.Value;
                if (sess == null || !ssh.CheckControl(sess.Client)) continue;
                Host h = Hosts.FirstOrDefault(delegate(Host x) { return x.Id == kv.Key; });
                if (h == null) continue;
                long start;
                if (!sessionStart.TryGetValue(kv.Key, out start)) start = now;
                int up = (int)(Math.Max(0L, now - start) / 1000L);
                int count = Tunnels.Count(delegate(Tunnel t) { return t.HostId == kv.Key && t.Status == "up"; });
                outList.Add(new SessionInfo
                {
                    HostId = kv.Key,
                    HostName = h.Name,
                    User = h.User,
                    Addr = h.Addr,
                    Port = h.Port,
                    StartedAt = start,
                    Uptime = up,
                    TunnelCount = count,
                    Sent = null,
                    Read = null
                });
            }
            outList.Sort(delegate(SessionInfo a, SessionInfo b) { return a.StartedAt.CompareTo(b.StartedAt); });
            return outList;
        }

        private Dictionary<string, List<TunnelEvent>> BuildEventsLocked()
        {
            var d = new Dictionary<string, List<TunnelEvent>>();
            foreach (var kv in eventLog)
            {
                var list = new List<TunnelEvent>();
                for (int i = 0; i < kv.Value.Count; i++)
                {
                    list.Add(new TunnelEvent { Time = kv.Value[i].Time, Text = kv.Value[i].Text });
                }
                d[kv.Key] = list;
            }
            return d;
        }

        public Snapshot GetSnapshot()
        {
            lock (gate) { return BuildSnapshotLocked(); }
        }

        // ---------- lookups ----------

        public Host GetHost(string id)
        {
            lock (gate) { return Hosts.FirstOrDefault(delegate(Host h) { return h.Id == id; }); }
        }

        public Tunnel GetTunnel(string id)
        {
            lock (gate) { return Tunnels.FirstOrDefault(delegate(Tunnel t) { return t.Id == id; }); }
        }

        public KeyInfo GetKey(string id)
        {
            lock (gate)
            {
                var k = Keys.FirstOrDefault(delegate(KeyInfo x) { return x.Id == id; });
                if (k != null) return k;
                return DefaultKeys.FirstOrDefault(delegate(KeyInfo x) { return x.Id == id; });
            }
        }

        public bool IsDefaultKey(string id)
        {
            lock (gate) { return DefaultKeys.Any(delegate(KeyInfo k) { return k.Id == id; }); }
        }

        public virtual string GetKeyPrivate(string id)
        {
            lock (gate)
            {
                if (Keys.Any(delegate(KeyInfo k) { return k.Id == id; }))
                {
                    return Secrets.Get("key." + id) ?? "";
                }
                var dk = DefaultKeys.FirstOrDefault(delegate(KeyInfo k) { return k.Id == id; });
                if (dk != null && !string.IsNullOrEmpty(dk.Path))
                {
                    try { return File.ReadAllText(dk.Path); }
                    catch { return ""; }
                }
                return "";
            }
        }

        public virtual bool IsBusy(string id)
        {
            lock (gate) { return busy.Contains(id); }
        }

        private bool RefreshDefaultKeysLocked(bool force)
        {
            string sig = DefaultKeyScanner.Signature(SshDirectory);
            if (!force && sig == lastDefaultKeysSignature) return false;
            var before = DefaultKeys;
            var scanned = DefaultKeyScanner.Scan(SshDirectory);
            DefaultKeys = scanned;
            lastDefaultKeysSignature = DefaultKeyScanner.Signature(SshDirectory);
            return !SameKeys(scanned, before);
        }

        private static bool SameKeys(List<KeyInfo> a, List<KeyInfo> b)
        {
            if (ReferenceEquals(a, b)) return true;
            if (a == null || b == null) return false;
            if (a.Count != b.Count) return false;
            for (int i = 0; i < a.Count; i++)
            {
                var x = a[i];
                var y = b[i];
                if (x.Id != y.Id || x.Name != y.Name || x.Bits != y.Bits || x.Origin != y.Origin ||
                    x.Date != y.Date || x.Fingerprint != y.Fingerprint || x.PublicKey != y.PublicKey || x.Path != y.Path)
                {
                    return false;
                }
            }
            return true;
        }

        public virtual bool RefreshDefaultKeys(bool force = false)
        {
            lock (gate) { return RefreshDefaultKeysLocked(force); }
        }

        public virtual PemPickResult ReadPemFile(string path)
        {
            return PemFileReader.Read(path);
        }

        // ---------- credentials helpers ----------

        private string HostPasswordLocked(string id)
        {
            return Secrets.Get("host." + id) ?? "";
        }

        private void SetHostPasswordLocked(string id, string pw)
        {
            if (string.IsNullOrEmpty(pw)) Secrets.Delete("host." + id);
            else Secrets.Set(pw, "host." + id);
        }

        private void SetKeyPrivateLocked(string id, string pem)
        {
            if (string.IsNullOrEmpty(pem)) Secrets.Delete("key." + id);
            else Secrets.Set(pem, "key." + id);
        }

        private string KeyPrivateLocked(string id)
        {
            if (Keys.Any(delegate(KeyInfo k) { return k.Id == id; }))
            {
                return Secrets.Get("key." + id) ?? "";
            }
            var dk = DefaultKeys.FirstOrDefault(delegate(KeyInfo k) { return k.Id == id; });
            if (dk != null && !string.IsNullOrEmpty(dk.Path))
            {
                try { return File.ReadAllText(dk.Path); }
                catch { return ""; }
            }
            return "";
        }

        // ---------- runtime bookkeeping ----------

        private long NowMs()
        {
            return (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
        }

        private int IndexOfTunnelLocked(string id)
        {
            for (int i = 0; i < Tunnels.Count; i++)
            {
                if (Tunnels[i].Id == id) return i;
            }
            return -1;
        }

        private int GenOfLocked(string id)
        {
            int g;
            return gens.TryGetValue(id, out g) ? g : 0;
        }

        private void BumpGenLocked(string id)
        {
            gens[id] = GenOfLocked(id) + 1;
        }

        private void LogEventLocked(string tunnelId, string text)
        {
            List<TunnelEvent> arr;
            if (!eventLog.TryGetValue(tunnelId, out arr))
            {
                arr = new List<TunnelEvent>();
                eventLog[tunnelId] = arr;
            }
            arr.Add(new TunnelEvent { Time = DMValidation.ClockTime(), Text = text });
            if (arr.Count > 50) arr.RemoveRange(0, arr.Count - 50);
        }

        private void TouchActiveLocked(string hostId)
        {
            lastActive[hostId] = NowMs();
        }

        private void SessionEstablishedLocked(string hostId)
        {
            long now = NowMs();
            sessionStart[hostId] = now;
            lastActive[hostId] = now;
        }

        private void ClearSessionRuntimeLocked(string hostId)
        {
            sessionStart.Remove(hostId);
            lastActive.Remove(hostId);
        }

        // ---------- settings ----------

        public void SetSystemDark(bool dark)
        {
            SystemDark = dark;
            Raise(new SystemThemeEvent { Dark = dark });
        }

        public void SetThemeMode(string mode)
        {
            if (mode != "system" && mode != "light" && mode != "dark") return;
            Locked(delegate
            {
                Settings.ThemeMode = mode;
                PersistLocked();
                EmitState();
            });
        }

        public void SetHbSeconds(int sec)
        {
            if (sec != 10 && sec != 30 && sec != 60) return;
            Locked(delegate
            {
                Settings.HbSeconds = sec;
                PersistLocked();
                EmitState();
            });
        }

        public void SetDefaultLan(bool on)
        {
            Locked(delegate
            {
                Settings.DefaultLan = on;
                PersistLocked();
                EmitState();
            });
        }

        public void SetAutoReconnect(bool on)
        {
            Locked(delegate
            {
                Settings.AutoReconnect = on;
                PersistLocked();
                EmitState();
            });
        }

        public void SetIdleMinutes(int minutes)
        {
            Locked(delegate
            {
                Settings.IdleMinutes = DMValidation.NormalizeIdleMinutes(minutes);
                PersistLocked();
                EmitState();
            });
        }

        public void SetIntranetEnabled(bool on)
        {
            Locked(delegate
            {
                Settings.IntranetEnabled = on;
                PersistLocked();
                EmitState();
            });
        }

        // ---------- ticker / lifecycle ----------

        public void StartTicker()
        {
            Locked(delegate
            {
                if (ticker != null || shuttingDown) return;
                ticker = new Timer(delegate { TickSafe(); }, null, 1000, 1000);
            });
        }

        private void TickSafe()
        {
            try { Tick(); }
            catch { }
        }

        public void Shutdown()
        {
            List<SshClient> clients = new List<SshClient>();
            List<ForwardedPortLocal> ports = new List<ForwardedPortLocal>();
            Locked(delegate
            {
                shuttingDown = true;
                CancelGraceLocked();
                if (ticker != null) { try { ticker.Dispose(); } catch { } ticker = null; }
                ResumeWaiterLocked(false);
                pendingPrompt = null;
                PersistLocked();
                foreach (var kv in forwards)
                {
                    if (kv.Value != null) ports.Add(kv.Value);
                }
                forwards.Clear();
                foreach (var kv in controls)
                {
                    if (kv.Value != null && kv.Value.Client != null) clients.Add(kv.Value.Client);
                }
                controls.Clear();
                sessionStart.Clear();
                lastActive.Clear();
                probing.Clear();
                busy.Clear();
                for (int i = 0; i < Hosts.Count; i++) Hosts[i].Up = false;
            });
            for (int i = 0; i < ports.Count; i++)
            {
                try { if (ports[i].IsStarted) ports[i].Stop(); } catch { }
                try { ports[i].Dispose(); } catch { }
            }
            for (int i = 0; i < clients.Count; i++)
            {
                try { ssh.StopControl(clients[i]); } catch { }
            }
        }

        private void CancelGraceLocked()
        {
            if (networkGraceCts != null)
            {
                try { networkGraceCts.Cancel(); } catch { }
                try { networkGraceCts.Dispose(); } catch { }
                networkGraceCts = null;
            }
        }

        public void HandleForeground()
        {
            List<string> probeIds = new List<string>();
            List<string> reconnectIds = new List<string>();
            Locked(delegate
            {
                bool changed = RefreshDefaultKeysLocked(false);
                var ids = Tunnels.Select(delegate(Tunnel t) { return t.Id; }).ToList();
                foreach (var id in ids)
                {
                    int i = IndexOfTunnelLocked(id);
                    if (i < 0) continue;
                    if (Tunnels[i].Status == "up")
                    {
                        Tunnels[i].Hb = 0;
                        changed = true;
                        probeIds.Add(id);
                    }
                    else if (Tunnels[i].Status == "down" && Tunnels[i].RetryEnabled && pendingPrompt == null && !busy.Contains(id))
                    {
                        Tunnels[i].RetryIn = 0;
                        changed = true;
                        reconnectIds.Add(id);
                    }
                }
                if (changed) EmitState();
            });
            for (int i = 0; i < probeIds.Count; i++) ProbeTunnel(probeIds[i]);
            for (int i = 0; i < reconnectIds.Count; i++) ScheduleReconnect(reconnectIds[i]);
        }

        public void HandleNetworkChange(bool available, double graceSeconds = 2.5)
        {
            if (!available)
            {
                CancellationTokenSource old = null;
                CancellationTokenSource cts = null;
                Locked(delegate
                {
                    if (networkOffline) return;
                    networkOffline = true;
                    old = networkGraceCts;
                    cts = new CancellationTokenSource();
                    networkGraceCts = cts;
                });
                if (cts == null) return;
                if (old != null && !ReferenceEquals(old, cts))
                {
                    try { old.Cancel(); } catch { }
                    try { old.Dispose(); } catch { }
                }
                double sec = graceSeconds < 0 ? 0 : graceSeconds;
                int delayMs = (int)(sec * 1000);
                Task.Run(async delegate
                {
                    try { await Task.Delay(delayMs, cts.Token).ConfigureAwait(false); }
                    catch (OperationCanceledException) { return; }
                    catch (Exception) { return; }
                    Locked(delegate
                    {
                        if (!networkOffline) return;
                        if (!ReferenceEquals(networkGraceCts, cts)) return;
                        networkGraceCts = null;
                        TeardownForNetworkLossLocked();
                    });
                });
                return;
            }

            CancellationTokenSource grace = null;
            Locked(delegate
            {
                networkOffline = false;
                grace = networkGraceCts;
                networkGraceCts = null;
            });
            if (grace != null)
            {
                try { grace.Cancel(); } catch { }
                try { grace.Dispose(); } catch { }
            }
            List<string> probeIds = new List<string>();
            List<string> reconnectIds = new List<string>();
            Locked(delegate
            {
                var ids = Tunnels.Select(delegate(Tunnel t) { return t.Id; }).ToList();
                bool changed = false;
                foreach (var id in ids)
                {
                    int i = IndexOfTunnelLocked(id);
                    if (i < 0) continue;
                    if (Tunnels[i].Status == "up")
                    {
                        Tunnels[i].Hb = 0;
                        changed = true;
                        probeIds.Add(id);
                    }
                    else if (Tunnels[i].Status == "down" && Tunnels[i].RetryEnabled && pendingPrompt == null && !busy.Contains(id))
                    {
                        Tunnels[i].RetryIn = 0;
                        changed = true;
                        reconnectIds.Add(id);
                    }
                }
                if (changed) EmitState();
            });
            for (int i = 0; i < probeIds.Count; i++) ProbeTunnel(probeIds[i]);
            for (int i = 0; i < reconnectIds.Count; i++) ScheduleReconnect(reconnectIds[i]);
        }
    }
}
