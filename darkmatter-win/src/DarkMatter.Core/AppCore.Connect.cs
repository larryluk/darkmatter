using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Renci.SshNet;

namespace DarkMatter.Core
{
    public partial class AppCore
    {
        private static HostFormData CloneForm(HostFormData f)
        {
            if (f == null) return new HostFormData();
            return new HostFormData
            {
                EditingId = f.EditingId,
                Name = f.Name,
                Addr = f.Addr,
                Port = f.Port,
                User = f.User,
                Auth = f.Auth,
                Password = f.Password,
                KeyId = f.KeyId
            };
        }

        private ConnectSession BeginSessionLocked(HostFormData draft, string hostId, bool isNew)
        {
            ResumeWaiterLocked(false);
            pendingPrompt = null;
            var s = new ConnectSession
            {
                Id = DMValidation.NewId("c"),
                Draft = draft,
                HostId = hostId,
                NewHostId = isNew ? DMValidation.NewId("h") : null,
                IsNew = isNew,
                Editing = false,
                Password = draft.Password ?? "",
                KeyId = draft.KeyId ?? "",
                Steps = new List<int> { 1, 0, 0 },
                Phase = "connecting",
                TrustInfo = null,
                Attempt = 0
            };
            if (isNew) s.Draft.EditingId = null;
            connectSession = s;
            return s;
        }

        private ConnectStateData ConnectDataLocked(ConnectSession s, string phase, string error)
        {
            string hid = s.HostId ?? s.NewHostId;
            return new ConnectStateData
            {
                SessionId = s.Id,
                HostId = hid,
                HostName = s.Draft.Name,
                Addr = s.Draft.Addr,
                Port = s.Draft.Port,
                User = s.Draft.User,
                Auth = s.Draft.Auth,
                Steps = new List<int>(s.Steps),
                Phase = phase,
                Error = error,
                IsNew = s.IsNew,
                Editing = s.Editing
            };
        }

        private bool IsCurrentLocked(string sid, int attempt)
        {
            var s = connectSession;
            return s != null && s.Id == sid && s.Attempt == attempt;
        }

        private void FailConnect(string sid, int attempt, string message)
        {
            Locked(delegate
            {
                if (!IsCurrentLocked(sid, attempt) || connectSession == null) return;
                ResumeWaiterLocked(false);
                pendingPrompt = null;
                Emit(new ConnectStateEvent { State = ConnectDataLocked(connectSession, "failed", message) });
            });
        }

        private void CancelConnectLocked(string sid, int attempt)
        {
            if (!IsCurrentLocked(sid, attempt) || connectSession == null) return;
            var s = connectSession;
            connectSession = null;
            pendingPrompt = null;
            Emit(new ConnectStateEvent { State = ConnectDataLocked(s, "cancelled", null) });
        }

        private void SetSteps(string sid, int attempt, List<int> steps)
        {
            Locked(delegate
            {
                if (!IsCurrentLocked(sid, attempt) || connectSession == null) return;
                connectSession.Steps = steps;
                Emit(new ConnectStateEvent { State = ConnectDataLocked(connectSession, "connecting", null) });
            });
        }

        public virtual void ConnectDraft(HostFormData form)
        {
            if (form == null) return;
            string dupId = null;
            string startSid = null;
            Locked(delegate
            {
                string name = (form.Name ?? "").Trim();
                string addr = (form.Addr ?? "").Trim();
                string user = (form.User ?? "").Trim();
                var dup = Hosts.FirstOrDefault(delegate(Host h) { return h.Addr == addr && h.Port == form.Port && h.User == user; });
                if (dup != null)
                {
                    dupId = dup.Id;
                    Toast("已存在相同主机，直接连接");
                    return;
                }
                var draft = CloneForm(form);
                draft.Name = name;
                draft.Addr = addr;
                draft.User = user;
                draft.EditingId = null;
                var s = BeginSessionLocked(draft, null, true);
                Emit(new ConnectStateEvent { State = ConnectDataLocked(s, "connecting", null) });
                startSid = s.Id;
            });
            if (dupId != null)
            {
                StartConnectExisting(dupId);
                return;
            }
            if (startSid != null) StartRunConnect(startSid, 0);
        }

        public virtual void StartConnectExisting(string hostId)
        {
            string startSid = null;
            Locked(delegate
            {
                var h = Hosts.FirstOrDefault(delegate(Host x) { return x.Id == hostId; });
                if (h == null) return;
                var draft = new HostFormData
                {
                    EditingId = h.Id,
                    Name = h.Name,
                    Addr = h.Addr,
                    Port = h.Port,
                    User = h.User,
                    Auth = h.Auth,
                    Password = h.Auth == "password" ? HostPasswordLocked(h.Id) : "",
                    KeyId = h.KeyId
                };
                var s = BeginSessionLocked(draft, h.Id, false);
                Emit(new ConnectStateEvent { State = ConnectDataLocked(s, "connecting", null) });
                startSid = s.Id;
            });
            if (startSid != null) StartRunConnect(startSid, 0);
        }

        public virtual void RetryConnect(string sessionId)
        {
            int attempt = 0;
            bool start = false;
            Locked(delegate
            {
                var s = connectSession;
                if (s == null || s.Id != sessionId) return;
                ResumeWaiterLocked(false);
                pendingPrompt = null;
                s.Attempt += 1;
                s.Steps = new List<int> { 1, 0, 0 };
                s.Phase = "connecting";
                s.TrustInfo = null;
                Emit(new ConnectStateEvent { State = ConnectDataLocked(s, "connecting", null) });
                attempt = s.Attempt;
                start = true;
            });
            if (start) StartRunConnect(sessionId, attempt);
        }

        public virtual void ConnectToEdit(string sessionId)
        {
            Locked(delegate
            {
                var s = connectSession;
                if (s == null || s.Id != sessionId) return;
                ResumeWaiterLocked(false);
                pendingPrompt = null;
                var draft = CloneForm(s.Draft);
                draft.EditingId = s.HostId;
                draft.Password = s.Password;
                connectSession = null;
                Emit(new HostEditEvent { Form = draft });
            });
        }

        private void StartRunConnect(string sid, int attempt)
        {
            Task.Run(async delegate
            {
                try { await RunConnectAsync(sid, attempt).ConfigureAwait(false); }
                catch { }
            });
        }

        private async Task RunConnectAsync(string sid, int attempt)
        {
            HostFormData draft;
            string hostForAuthId;
            string password;
            string hostId;
            lock (gate)
            {
                if (!IsCurrentLocked(sid, attempt) || connectSession == null) return;
                var s = connectSession;
                draft = CloneForm(s.Draft);
                hostForAuthId = s.HostId ?? s.NewHostId ?? DMValidation.NewId("h");
                password = s.Password ?? "";
                hostId = s.HostId;
            }
            if (draft.Auth == "password" && string.IsNullOrEmpty(password) && hostId != null)
            {
                lock (gate) { password = HostPasswordLocked(hostId); }
            }

            HostKeyInfo info;
            try
            {
                info = await Task.Run(delegate { return ssh.FetchHostKey(draft.Addr, draft.Port); }).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                FailConnect(sid, attempt, FriendlyError(ex));
                return;
            }
            lock (gate) { if (!IsCurrentLocked(sid, attempt)) return; }

            string trusted = "";
            lock (gate)
            {
                if (hostId != null)
                {
                    var h = Hosts.FirstOrDefault(delegate(Host x) { return x.Id == hostId; });
                    if (h != null) trusted = h.HostKeyFingerprint ?? "";
                }
            }

            if (trusted != info.Fingerprint)
            {
                bool mismatch = trusted.Length > 0;
                var tcs = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
                Locked(delegate
                {
                    if (!IsCurrentLocked(sid, attempt)) return;
                    promptCounter++;
                    var data = new HostKeyPromptData
                    {
                        Id = "p" + promptCounter,
                        HostId = hostId ?? "",
                        HostName = draft.Name,
                        Fingerprint = info.Fingerprint,
                        OldFingerprint = trusted,
                        Mismatch = mismatch,
                        Purpose = "connect"
                    };
                    pendingPrompt = new PendingPrompt { Data = data, Info = info, TunnelId = null, ConnectSessionId = sid };
                    promptWaiter = tcs;
                    Emit(new HostKeyPromptEvent { Prompt = data });
                });
                bool ok = await tcs.Task.ConfigureAwait(false);
                bool cancelled = false;
                Locked(delegate
                {
                    if (!IsCurrentLocked(sid, attempt)) { cancelled = true; return; }
                    if (!ok)
                    {
                        CancelConnectLocked(sid, attempt);
                        cancelled = true;
                        return;
                    }
                    if (connectSession != null && connectSession.Id == sid) connectSession.TrustInfo = info;
                });
                if (cancelled) return;
            }
            else
            {
                Locked(delegate
                {
                    if (!IsCurrentLocked(sid, attempt)) return;
                    if (connectSession != null && connectSession.Id == sid) connectSession.TrustInfo = info;
                });
            }

            HostKeyInfo trustedNow = null;
            Host hostForAuth = null;
            bool hasSession = false;
            Locked(delegate
            {
                if (!IsCurrentLocked(sid, attempt) || connectSession == null) return;
                var cur = connectSession;
                if (cur.TrustInfo == null) return;
                trustedNow = cur.TrustInfo;
                if (cur.HostId != null)
                {
                    int idx = Hosts.FindIndex(delegate(Host h) { return h.Id == cur.HostId; });
                    if (idx >= 0)
                    {
                        Hosts[idx].HostKeyFingerprint = trustedNow.Fingerprint;
                        Hosts[idx].HostKeyType = trustedNow.KeyType;
                        Hosts[idx].HostKeyData = trustedNow.KeyData;
                    }
                }
                var existing = cur.HostId == null ? null : Hosts.FirstOrDefault(delegate(Host h) { return h.Id == cur.HostId; });
                if (existing != null)
                {
                    hostForAuth = CloneHost(existing);
                }
                else
                {
                    hostForAuth = new Host
                    {
                        Id = hostForAuthId,
                        Name = draft.Name,
                        Addr = draft.Addr,
                        Port = draft.Port,
                        User = draft.User,
                        Auth = draft.Auth,
                        KeyId = draft.KeyId,
                        HostKeyFingerprint = trustedNow.Fingerprint,
                        HostKeyType = trustedNow.KeyType,
                        HostKeyData = trustedNow.KeyData,
                        Up = false
                    };
                }
                hasSession = true;
            });
            if (!hasSession || trustedNow == null || hostForAuth == null) return;

            string privateKey = null;
            if (draft.Auth == "key")
            {
                KeyInfo k = null;
                string pem = "";
                lock (gate)
                {
                    k = Keys.FirstOrDefault(delegate(KeyInfo x) { return x.Id == draft.KeyId; });
                    if (k == null) k = DefaultKeys.FirstOrDefault(delegate(KeyInfo x) { return x.Id == draft.KeyId; });
                    if (k != null) pem = KeyPrivateLocked(k.Id);
                }
                if (k == null)
                {
                    FailConnect(sid, attempt, SSHError.KeyMissing().Message);
                    return;
                }
                if (string.IsNullOrEmpty(pem))
                {
                    FailConnect(sid, attempt, SSHError.KeyMissing().Message);
                    return;
                }
                privateKey = pem;
            }
            else if (string.IsNullOrEmpty(password))
            {
                FailConnect(sid, attempt, "请填写密码");
                return;
            }

            SetSteps(sid, attempt, new List<int> { 2, 1, 0 });

            SshClient client;
            try
            {
                string pw = string.IsNullOrEmpty(password) ? null : password;
                Host hostArg = hostForAuth;
                HostKeyInfo infoArg = trustedNow;
                client = await Task.Run(delegate { return ssh.StartControl(hostArg, pw, privateKey, infoArg.Fingerprint); }).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                FailConnect(sid, attempt, FriendlyError(ex));
                return;
            }

            bool alive = false;
            lock (gate) { alive = IsCurrentLocked(sid, attempt); }
            if (!alive) { ssh.StopControl(client); return; }

            try { await Task.Delay(200).ConfigureAwait(false); } catch { }
            bool stale = false;
            Locked(delegate
            {
                if (!IsCurrentLocked(sid, attempt)) { stale = true; return; }
                connectSession.Steps = new List<int> { 2, 2, 1 };
                Emit(new ConnectStateEvent { State = ConnectDataLocked(connectSession, "connecting", null) });
            });
            if (stale) { ssh.StopControl(client); return; }

            try { await Task.Delay(200).ConfigureAwait(false); } catch { }
            ControlSession hookSess = null;
            string hookHostId = hostForAuthId;
            Locked(delegate
            {
                if (!IsCurrentLocked(sid, attempt)) { stale = true; return; }
                var cur = connectSession;
                cur.Steps = new List<int> { 2, 2, 2 };
                Emit(new ConnectStateEvent { State = ConnectDataLocked(cur, "connecting", null) });
                var sess = new ControlSession { HostId = hostForAuthId, Client = client, StartedAt = NowMs() };
                controls[hostForAuthId] = sess;
                SessionEstablishedLocked(hostForAuthId);
                Host finalHost;
                int hi = cur.HostId != null ? Hosts.FindIndex(delegate(Host h) { return h.Id == cur.HostId; }) : -1;
                if (hi >= 0)
                {
                    Hosts[hi].HostKeyFingerprint = trustedNow.Fingerprint;
                    Hosts[hi].HostKeyType = trustedNow.KeyType;
                    Hosts[hi].HostKeyData = trustedNow.KeyData;
                    Hosts[hi].Up = true;
                    finalHost = CloneHost(Hosts[hi]);
                }
                else
                {
                    var newHost = new Host
                    {
                        Id = hostForAuthId,
                        Name = draft.Name,
                        Addr = draft.Addr,
                        Port = draft.Port,
                        User = draft.User,
                        Auth = draft.Auth,
                        KeyId = draft.KeyId,
                        HostKeyFingerprint = trustedNow.Fingerprint,
                        HostKeyType = trustedNow.KeyType,
                        HostKeyData = trustedNow.KeyData,
                        Up = true
                    };
                    Hosts.Add(newHost);
                    if (newHost.Auth == "password") SetHostPasswordLocked(newHost.Id, password);
                    finalHost = CloneHost(newHost);
                }
                PersistLocked();
                EmitState();
                Toast("已连接 " + finalHost.Name);
                Emit(new ConnectStateEvent
                {
                    State = new ConnectStateData
                    {
                        SessionId = sid,
                        HostId = finalHost.Id,
                        HostName = finalHost.Name,
                        Addr = finalHost.Addr,
                        Port = finalHost.Port,
                        User = finalHost.User,
                        Auth = finalHost.Auth,
                        Steps = new List<int> { 2, 2, 2 },
                        Phase = "success",
                        Error = null,
                        IsNew = cur.IsNew,
                        Editing = cur.Editing
                    }
                });
                connectSession = null;
                hookSess = sess;
            });
            if (stale)
            {
                ssh.StopControl(client);
                return;
            }
            if (hookSess != null) HookClient(hookHostId, hookSess);
        }
    }
}
