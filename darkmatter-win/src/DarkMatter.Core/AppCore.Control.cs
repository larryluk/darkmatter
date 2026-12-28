using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Renci.SshNet;

namespace DarkMatter.Core
{
    public partial class AppCore
    {
        private readonly Dictionary<string, SemaphoreSlim> controlLocks = new Dictionary<string, SemaphoreSlim>();

        private SemaphoreSlim ControlLockForLocked(string hostId)
        {
            SemaphoreSlim sem;
            if (!controlLocks.TryGetValue(hostId, out sem))
            {
                sem = new SemaphoreSlim(1, 1);
                controlLocks[hostId] = sem;
            }
            return sem;
        }

        private void ResumeWaiterLocked(bool value)
        {
            var w = promptWaiter;
            if (w != null)
            {
                promptWaiter = null;
                try { w.TrySetResult(value); } catch { }
            }
        }

        private bool IsHostKeyError(Exception e)
        {
            var se = e as SSHError;
            if (se == null) return false;
            return se.Kind == SSHErrorKind.HostKeyUnknown || se.Kind == SSHErrorKind.HostKeyMismatch;
        }

        private string FriendlyError(Exception e)
        {
            var se = e as SSHError;
            if (se != null) return se.Message;
            return "操作失败，请重试";
        }

        private void HandleHostKeyErrorLocked(Exception error, string tunnelId)
        {
            var se = error as SSHError;
            if (se == null) return;
            var t = Tunnels.FirstOrDefault(delegate(Tunnel x) { return x.Id == tunnelId; });
            if (t == null) return;
            var h = Hosts.FirstOrDefault(delegate(Host x) { return x.Id == t.HostId; });
            if (h == null) return;
            if (se.Kind == SSHErrorKind.HostKeyUnknown)
            {
                OpenTunnelPromptLocked(h, tunnelId, new HostKeyInfo(se.Fingerprint, se.KeyType, se.KeyData), false, "");
            }
            else if (se.Kind == SSHErrorKind.HostKeyMismatch)
            {
                OpenTunnelPromptLocked(h, tunnelId, new HostKeyInfo(se.Fingerprint, se.KeyType, se.KeyData), true, se.OldFingerprint);
            }
        }

        private void OpenTunnelPromptLocked(Host host, string tunnelId, HostKeyInfo info, bool mismatch, string oldFingerprint)
        {
            LogEventLocked(tunnelId, "等待确认主机指纹");
            promptCounter++;
            var data = new HostKeyPromptData
            {
                Id = "p" + promptCounter,
                HostId = host.Id,
                HostName = host.Name,
                Fingerprint = info.Fingerprint,
                OldFingerprint = oldFingerprint ?? "",
                Mismatch = mismatch,
                Purpose = "tunnel"
            };
            pendingPrompt = new PendingPrompt { Data = data, Info = info, TunnelId = tunnelId, ConnectSessionId = null };
            Emit(new HostKeyPromptEvent { Prompt = data });
        }

        private SshClient DetachControlLocked(string hostId, List<ForwardedPortLocal> portsOut)
        {
            ControlSession sess = null;
            controls.TryGetValue(hostId, out sess);
            controls.Remove(hostId);
            ClearSessionRuntimeLocked(hostId);
            int hi = Hosts.FindIndex(delegate(Host h) { return h.Id == hostId; });
            if (hi >= 0 && Hosts[hi].Up) Hosts[hi].Up = false;
            var tunnelIds = Tunnels.Where(delegate(Tunnel t) { return t.HostId == hostId; }).Select(delegate(Tunnel t) { return t.Id; }).ToList();
            for (int i = 0; i < tunnelIds.Count; i++)
            {
                ForwardedPortLocal port;
                if (forwards.TryGetValue(tunnelIds[i], out port))
                {
                    forwards.Remove(tunnelIds[i]);
                    if (portsOut != null && port != null) portsOut.Add(port);
                }
            }
            return sess == null ? null : sess.Client;
        }

        private void StopPortsAndClient(List<ForwardedPortLocal> ports, SshClient client)
        {
            if (ports != null)
            {
                for (int i = 0; i < ports.Count; i++)
                {
                    try { if (ports[i].IsStarted) ports[i].Stop(); } catch { }
                    try { ports[i].Dispose(); } catch { }
                }
            }
            if (client != null)
            {
                try { ssh.StopControl(client); } catch { }
            }
        }

        /// <summary>Stops the control session for the host (Swift stopControlForHost).</summary>
        private void StopControlForHost(string hostId)
        {
            SshClient client = null;
            var ports = new List<ForwardedPortLocal>();
            Locked(delegate { client = DetachControlLocked(hostId, ports); });
            StopPortsAndClient(ports, client);
        }

        private Task StopControlForHostAsync(string hostId)
        {
            return Task.Run(delegate { StopControlForHost(hostId); });
        }

        private void StopAllTunnelsForHostLocked(string hostId)
        {
            var ids = Tunnels.Where(delegate(Tunnel t) { return t.HostId == hostId; }).Select(delegate(Tunnel t) { return t.Id; }).ToList();
            for (int i = 0; i < ids.Count; i++) StopTunnelInternalLocked(ids[i]);
            PersistLocked();
            EmitState();
        }

        public virtual Task DisconnectHostSessionAsync(string hostId)
        {
            return Task.Run(async delegate
            {
                Locked(delegate { StopAllTunnelsForHostLocked(hostId); });
                await StopControlForHostAsync(hostId).ConfigureAwait(false);
                Locked(delegate
                {
                    PersistLocked();
                    EmitState();
                    Toast("已断开会话");
                });
            });
        }

        private List<SshClient> TeardownForNetworkLossLocked()
        {
            var clients = new List<SshClient>();
            for (int i = 0; i < Tunnels.Count; i++)
            {
                if (Tunnels[i].Status != "up") continue;
                var downT = CloneTunnel(Tunnels[i]);
                CancelForwardLocked(downT);
                MarkDownLocked(i, "网络已断开");
            }
            var hids = controls.Keys.ToList();
            foreach (var hid in hids)
            {
                ControlSession sess = controls[hid];
                controls.Remove(hid);
                ClearSessionRuntimeLocked(hid);
                if (sess != null && sess.Client != null) clients.Add(sess.Client);
                int hi = Hosts.FindIndex(delegate(Host h) { return h.Id == hid; });
                if (hi >= 0) Hosts[hi].Up = false;
            }
            // drop forwards belonging to hosts whose control session was torn down
            var staleForwards = new List<string>();
            foreach (var kv in forwards)
            {
                var t = Tunnels.FirstOrDefault(delegate(Tunnel x) { return x.Id == kv.Key; });
                if (t == null || !controls.ContainsKey(t.HostId)) staleForwards.Add(kv.Key);
            }
            foreach (var tid in staleForwards) forwards.Remove(tid);
            PersistLocked();
            EmitState();
            return clients;
        }

        private void HookClient(string hostId, ControlSession sess)
        {
            if (sess == null || sess.Client == null) return;
            SshClient client = sess.Client;
            client.ErrorOccurred += delegate(object sender, Renci.SshNet.Common.ExceptionEventArgs e)
            {
                bool lost;
                try { lost = !client.IsConnected; }
                catch { lost = true; }
                if (!lost) return;
                Task.Run(delegate
                {
                    try
                    {
                        List<SshClient> dead = null;
                        Locked(delegate { dead = HandleControlLostLocked(hostId, sess); });
                        if (dead != null)
                        {
                            for (int i = 0; i < dead.Count; i++) ssh.StopControl(dead[i]);
                        }
                    }
                    catch { }
                });
            };
        }

        /// <summary>Swift controlExited: the live control connection dropped.</summary>
        private List<SshClient> HandleControlLostLocked(string hostId, ControlSession expected)
        {
            ControlSession cur;
            if (!controls.TryGetValue(hostId, out cur) || !ReferenceEquals(cur, expected)) return null;
            controls.Remove(hostId);
            ClearSessionRuntimeLocked(hostId);
            int hi = Hosts.FindIndex(delegate(Host h) { return h.Id == hostId; });
            if (hi >= 0 && Hosts[hi].Up) Hosts[hi].Up = false;
            var hostTunnelIds = Tunnels.Where(delegate(Tunnel t) { return t.HostId == hostId; }).Select(delegate(Tunnel t) { return t.Id; }).ToList();
            for (int i = 0; i < hostTunnelIds.Count; i++)
            {
                ForwardedPortLocal port;
                if (forwards.TryGetValue(hostTunnelIds[i], out port)) forwards.Remove(hostTunnelIds[i]);
            }
            for (int i = 0; i < Tunnels.Count; i++)
            {
                if (Tunnels[i].HostId == hostId && Tunnels[i].Status == "up")
                {
                    MarkDownLocked(i, "SSH 连接已断开");
                }
            }
            PersistLocked();
            EmitState();
            var outClients = new List<SshClient>();
            if (cur != null && cur.Client != null) outClients.Add(cur.Client);
            return outClients;
        }

        private async Task EnsureControlAsync(string hostId)
        {
            SemaphoreSlim sem;
            lock (gate) { sem = ControlLockForLocked(hostId); }
            await sem.WaitAsync().ConfigureAwait(false);
            try
            {
                Host hostObj;
                lock (gate)
                {
                    var h = Hosts.FirstOrDefault(delegate(Host x) { return x.Id == hostId; });
                    if (h == null) throw SSHError.Other("主机不存在");
                    hostObj = CloneHost(h);
                    ControlSession existing;
                    if (controls.TryGetValue(hostId, out existing) && existing != null && ssh.CheckControl(existing.Client))
                    {
                        int hi = Hosts.FindIndex(delegate(Host x) { return x.Id == hostId; });
                        if (hi >= 0 && !Hosts[hi].Up)
                        {
                            Hosts[hi].Up = true;
                            EmitState();
                        }
                        if (!sessionStart.ContainsKey(hostId)) SessionEstablishedLocked(hostId);
                        TouchActiveLocked(hostId);
                        return;
                    }
                }

                SshClient stale = null;
                var stalePorts = new List<ForwardedPortLocal>();
                Locked(delegate { stale = DetachControlLocked(hostId, stalePorts); });
                StopPortsAndClient(stalePorts, stale);

                HostKeyInfo info = await Task.Run(delegate { return ssh.FetchHostKey(hostObj.Addr, hostObj.Port); }).ConfigureAwait(false);
                string trusted = hostObj.HostKeyFingerprint ?? "";
                if (trusted != info.Fingerprint)
                {
                    if (trusted.Length == 0) throw SSHError.HostKeyUnknown(info);
                    throw SSHError.HostKeyMismatch(trusted, info);
                }

                string password = null;
                string privateKey = null;
                lock (gate)
                {
                    if (hostObj.Auth == "key")
                    {
                        var k = Keys.FirstOrDefault(delegate(KeyInfo x) { return x.Id == hostObj.KeyId; });
                        if (k == null) k = DefaultKeys.FirstOrDefault(delegate(KeyInfo x) { return x.Id == hostObj.KeyId; });
                        if (k == null) throw SSHError.KeyMissing();
                        string pem = KeyPrivateLocked(k.Id);
                        if (string.IsNullOrEmpty(pem)) throw SSHError.KeyMissing();
                        privateKey = pem;
                    }
                    else
                    {
                        string pw = HostPasswordLocked(hostId);
                        if (string.IsNullOrEmpty(pw)) throw SSHError.PasswordMissing();
                        password = pw;
                    }
                }

                SshClient client = await Task.Run(delegate { return ssh.StartControl(hostObj, password, privateKey, info.Fingerprint); }).ConfigureAwait(false);

                bool abort;
                lock (gate) { abort = shuttingDown; }
                if (abort)
                {
                    ssh.StopControl(client);
                    throw SSHError.Other("操作失败，请重试");
                }

                var sess = new ControlSession { HostId = hostId, Client = client, StartedAt = NowMs() };
                Locked(delegate
                {
                    controls[hostId] = sess;
                    SessionEstablishedLocked(hostId);
                    int hi = Hosts.FindIndex(delegate(Host x) { return x.Id == hostId; });
                    if (hi >= 0) Hosts[hi].Up = true;
                    EmitState();
                });
                HookClient(hostId, sess);
            }
            finally
            {
                sem.Release();
            }
        }
    }
}
