using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Renci.SshNet;

namespace DarkMatter.Core
{
    public partial class AppCore
    {
        // ---------- forward bookkeeping ----------

                private void AttachForwardEvents(string tunnelId, ForwardedPortLocal port)
        {
            if (port == null) return;
            port.Closing += delegate { HandleForwardGone(tunnelId, port); };
            port.Exception += delegate(object sender, Renci.SshNet.Common.ExceptionEventArgs e) { HandleForwardGone(tunnelId, port); };
        }

        // Swift forwardExited: the forward ended on its own -> mark the tunnel down.
        private void HandleForwardGone(string tunnelId, ForwardedPortLocal port)
        {
            Task.Run(delegate
            {
                try
                {
                    Locked(delegate
                    {
                        ForwardedPortLocal current;
                        if (!forwards.TryGetValue(tunnelId, out current) || !ReferenceEquals(current, port)) return;
                        forwards.Remove(tunnelId);
                        int i = IndexOfTunnelLocked(tunnelId);
                        if (i < 0 || Tunnels[i].Status != "up") return;
                        MarkDownLocked(i, "SSH 连接已断开");
                        PersistLocked();
                        EmitState();
                    });
                }
                catch { }
            });
        }

        private void CancelForwardLocked(Tunnel t)
        {
            if (t == null) return;
            ForwardedPortLocal port;
            if (!forwards.TryGetValue(t.Id, out port)) return;
            forwards.Remove(t.Id);
            if (port == null) return;
            SshClient client = null;
            ControlSession cs;
            if (controls.TryGetValue(t.HostId, out cs) && cs != null) client = cs.Client;
            try { ssh.CancelForward(client, port); } catch { }
        }

        private void MarkDownLocked(int i, string error)
        {
            string tid = Tunnels[i].Id;
            lastProbeConclusion.Remove(tid);
            LogEventLocked(tid, "连接断开：" + error);
            probeFailures.Reset(tid);
            Tunnels[i].Status = "down";
            Tunnels[i].Hb = 0;
            Tunnels[i].Ms = 0;
            Tunnels[i].LastError = error;
            if (Tunnels[i].RetryEnabled)
            {
                if (Tunnels[i].Retries <= 0) Tunnels[i].Retries = 1;
                Tunnels[i].RetryIn = DMValidation.BackoffFor(Tunnels[i].Retries);
            }
            else
            {
                Tunnels[i].RetryIn = 0;
            }
        }

        // ---------- start / stop ----------

        public virtual Task<bool> StartTunnelAsync(string id, bool quiet = false)
        {
            return Task.Run(async delegate
            {
                return await StartTunnelCoreAsync(id, quiet).ConfigureAwait(false);
            });
        }

        private async Task<bool> StartTunnelCoreAsync(string id, bool quiet)
        {
            string hostId;
            int g;
            lock (gate)
            {
                var t0 = Tunnels.FirstOrDefault(delegate(Tunnel t) { return t.Id == id; });
                if (t0 == null) return false;
                if (t0.Status == "up") return true;
                if (busy.Contains(id) || shuttingDown)
                {
                    if (!quiet) Toast("隧道正忙，请稍后再试");
                    return false;
                }
                busy.Add(id);
                g = GenOfLocked(id);
                hostId = t0.HostId;
                TouchActiveLocked(hostId);
                int i = IndexOfTunnelLocked(id);
                if (i >= 0) Tunnels[i].LastError = null;
            }
            try
            {
                await EnsureControlAsync(hostId).ConfigureAwait(false);

                Tunnel cur = null;
                SshClient client = null;
                bool aborted = false;
                Locked(delegate
                {
                    var t = Tunnels.FirstOrDefault(delegate(Tunnel x) { return x.Id == id; });
                    if (t == null || GenOfLocked(id) != g || shuttingDown)
                    {
                        aborted = true;
                        return;
                    }
                    if (Hosts.FirstOrDefault(delegate(Host h) { return h.Id == t.HostId; }) == null)
                    {
                        throw SSHError.Other("主机不存在");
                    }
                    ControlSession cs;
                    if (controls.TryGetValue(t.HostId, out cs) && cs != null) client = cs.Client;
                    cur = CloneTunnel(t);
                });
                if (aborted) return false;

                ForwardedPortLocal port = await Task.Run(delegate { return ssh.AddForward(client, cur); }).ConfigureAwait(false);

                bool stale = false;
                Locked(delegate
                {
                    if (GenOfLocked(id) != g || shuttingDown)
                    {
                        stale = true;
                        return;
                    }
                    int i = IndexOfTunnelLocked(id);
                    if (i < 0)
                    {
                        stale = true;
                        return;
                    }
                    forwards[id] = port;
                    AttachForwardEvents(id, port);
                    Tunnels[i].Status = "up";
                    Tunnels[i].Hb = 0;
                    Tunnels[i].Uptime = 0;
                    Tunnels[i].RetryIn = 0;
                    Tunnels[i].Retries = 0;
                    Tunnels[i].Probe = "pending";
                    Tunnels[i].Web = null;
                    Tunnels[i].Ms = 0;
                    Tunnels[i].LastUp = true;
                    Tunnels[i].LastError = null;
                    probeFailures.RecordSuccess(id);
                    LogEventLocked(id, "启动成功");
                    PersistLocked();
                    EmitState();
                    if (!quiet) Toast("隧道已启动");
                });
                if (stale)
                {
                    ssh.CancelForward(client, port);
                    return false;
                }
                ProbeTunnel(id);
                return true;
            }
            catch (Exception ex)
            {
                string msg = FriendlyError(ex);
                bool hostKey = IsHostKeyError(ex);
                Locked(delegate
                {
                    int i = IndexOfTunnelLocked(id);
                    if (i >= 0)
                    {
                        Tunnels[i].Status = "down";
                        Tunnels[i].Hb = 0;
                        Tunnels[i].Ms = 0;
                        Tunnels[i].Retries = Math.Max(1, Tunnels[i].Retries);
                        Tunnels[i].RetryIn = Tunnels[i].RetryEnabled ? DMValidation.BackoffFor(Tunnels[i].Retries) : 0;
                        Tunnels[i].LastError = msg;
                    }
                    HandleHostKeyErrorLocked(ex, id);
                    if (hostKey)
                    {
                        int j = IndexOfTunnelLocked(id);
                        if (j >= 0) Tunnels[j].RetryIn = 0;
                    }
                    LogEventLocked(id, "启动失败：" + msg);
                    PersistLocked();
                    EmitState();
                    if (!quiet) Toast(msg);
                });
                return false;
            }
            finally
            {
                Locked(delegate { busy.Remove(id); });
            }
        }

        public virtual void StopTunnel(string id, bool quiet = false)
        {
            Locked(delegate
            {
                if (IndexOfTunnelLocked(id) < 0) return;
                StopTunnelInternalLocked(id);
                PersistLocked();
                EmitState();
                if (!quiet) Toast("隧道已停止");
            });
        }

        private void StopTunnelInternalLocked(string id)
        {
            BumpGenLocked(id);
            int i = IndexOfTunnelLocked(id);
            if (i >= 0 && Tunnels[i].Status != "off")
            {
                CancelForwardLocked(Tunnels[i]);
                LogEventLocked(id, "已停止");
                TouchActiveLocked(Tunnels[i].HostId);
            }
            else if (i >= 0)
            {
                CancelForwardLocked(Tunnels[i]);
            }
            probing.Remove(id);
            probeFailures.Reset(id);
            lastProbeConclusion.Remove(id);
            int j = IndexOfTunnelLocked(id);
            if (j >= 0)
            {
                Tunnels[j].Status = "off";
                Tunnels[j].Hb = 0;
                Tunnels[j].Uptime = 0;
                Tunnels[j].RetryIn = 0;
                Tunnels[j].Retries = 0;
                Tunnels[j].Ms = 0;
                Tunnels[j].Probe = "pending";
                Tunnels[j].Web = null;
                Tunnels[j].LastUp = false;
                Tunnels[j].LastError = null;
            }
        }

        // ---------- reconnect ----------

        private void ScheduleReconnect(string id)
        {
            Task.Run(async delegate
            {
                try { await AttemptReconnectAsync(id, false).ConfigureAwait(false); }
                catch { }
            });
        }

        private async Task AttemptReconnectAsync(string id, bool manual)
        {
            string hostId;
            int g;
            lock (gate)
            {
                var t0 = Tunnels.FirstOrDefault(delegate(Tunnel t) { return t.Id == id; });
                if (t0 == null || t0.Status != "down" || busy.Contains(id) || shuttingDown || pendingPrompt != null) return;
                busy.Add(id);
                g = GenOfLocked(id);
                hostId = t0.HostId;
                TouchActiveLocked(hostId);
                int attemptNo = Math.Max(1, t0.Retries);
                LogEventLocked(id, manual ? "手动重试" : "自动重连尝试（第 " + attemptNo + " 次）");
                int i = IndexOfTunnelLocked(id);
                if (i >= 0) Tunnels[i].RetryIn = 0;
                EmitState();
            }
            try
            {
                await EnsureControlAsync(hostId).ConfigureAwait(false);

                Tunnel cur = null;
                SshClient client = null;
                bool skip = false;
                Locked(delegate
                {
                    var t = Tunnels.FirstOrDefault(delegate(Tunnel x) { return x.Id == id; });
                    if (t == null || t.Status != "down" || GenOfLocked(id) != g || shuttingDown)
                    {
                        skip = true;
                        return;
                    }
                    if (Hosts.FirstOrDefault(delegate(Host h) { return h.Id == t.HostId; }) == null)
                    {
                        throw SSHError.Other("主机不存在");
                    }
                    ControlSession cs;
                    if (controls.TryGetValue(t.HostId, out cs) && cs != null) client = cs.Client;
                    cur = CloneTunnel(t);
                });
                if (skip) return;

                ForwardedPortLocal port = await Task.Run(delegate { return ssh.AddForward(client, cur); }).ConfigureAwait(false);

                bool stale = false;
                Locked(delegate
                {
                    var now = Tunnels.FirstOrDefault(delegate(Tunnel x) { return x.Id == id; });
                    if (GenOfLocked(id) != g || now == null || now.Status != "down")
                    {
                        stale = true;
                        return;
                    }
                    int i = IndexOfTunnelLocked(id);
                    forwards[id] = port;
                    AttachForwardEvents(id, port);
                    Tunnels[i].Status = "up";
                    Tunnels[i].Hb = 0;
                    Tunnels[i].Uptime = 0;
                    Tunnels[i].RetryIn = 0;
                    Tunnels[i].Retries = 0;
                    Tunnels[i].Reconnected += 1;
                    Tunnels[i].Ms = 0;
                    Tunnels[i].LastUp = true;
                    Tunnels[i].LastError = null;
                    Tunnels[i].Probe = "pending";
                    Tunnels[i].Web = null;
                    probeFailures.RecordSuccess(id);
                    LogEventLocked(id, "自动重连成功");
                    TouchActiveLocked(hostId);
                    PersistLocked();
                    EmitState();
                    Toast("已自动重连");
                });
                if (stale)
                {
                    ssh.CancelForward(client, port);
                    return;
                }
                ProbeTunnel(id);
            }
            catch (Exception ex)
            {
                Locked(delegate
                {
                    int i = IndexOfTunnelLocked(id);
                    if (i >= 0 && Tunnels[i].Status == "down")
                    {
                        if (IsHostKeyError(ex))
                        {
                            Tunnels[i].RetryIn = 0;
                            Tunnels[i].LastError = FriendlyError(ex);
                            HandleHostKeyErrorLocked(ex, id);
                        }
                        else
                        {
                            Tunnels[i].Retries += 1;
                            Tunnels[i].RetryIn = Tunnels[i].RetryEnabled ? DMValidation.BackoffFor(Tunnels[i].Retries) : 0;
                            Tunnels[i].LastError = FriendlyError(ex);
                        }
                    }
                    PersistLocked();
                    EmitState();
                });
            }
            finally
            {
                Locked(delegate { busy.Remove(id); });
            }
        }

        // ---------- ticker / idle ----------

        private void Tick()
        {
            List<string> probeIds = new List<string>();
            List<string> reconnectIds = new List<string>();
            List<string> idleHosts = new List<string>();
            List<SshClient> deadClients = null;
            Locked(delegate
            {
                int hbSec = Math.Max(1, Settings.HbSeconds);
                bool changed = false;
                var ids = Tunnels.Select(delegate(Tunnel t) { return t.Id; }).ToList();
                for (int k = 0; k < ids.Count; k++)
                {
                    string id = ids[k];
                    int i = IndexOfTunnelLocked(id);
                    if (i < 0) continue;
                    if (Tunnels[i].Status == "up")
                    {
                        Tunnels[i].Uptime += 1;
                        Tunnels[i].Hb += 1;
                        changed = true;
                        if (Tunnels[i].Hb >= hbSec)
                        {
                            Tunnels[i].Hb = 0;
                            probeIds.Add(id);
                        }
                    }
                    else if (Tunnels[i].Status == "down")
                    {
                        changed = true;
                        if (Tunnels[i].RetryEnabled && pendingPrompt == null)
                        {
                            if (Tunnels[i].RetryIn > 0)
                            {
                                Tunnels[i].RetryIn -= 1;
                                if (Tunnels[i].RetryIn <= 0 && !busy.Contains(id)) reconnectIds.Add(id);
                            }
                            else if (!busy.Contains(id))
                            {
                                reconnectIds.Add(id);
                            }
                        }
                    }
                }

                // Detect dropped control connections (Swift controlExited via process exit).
                var lost = new List<KeyValuePair<string, ControlSession>>();
                foreach (var kv in controls)
                {
                    if (kv.Value == null || !ssh.CheckControl(kv.Value.Client)) lost.Add(kv);
                }
                if (lost.Count > 0)
                {
                    deadClients = new List<SshClient>();
                    for (int i = 0; i < lost.Count; i++)
                    {
                        var dead = HandleControlLostLocked(lost[i].Key, lost[i].Value);
                        if (dead != null) deadClients.AddRange(dead);
                    }
                }

                idleHosts = CheckIdleSessionsLocked();
                if (changed || controls.Count > 0) EmitState();
            });

            if (deadClients != null)
            {
                for (int i = 0; i < deadClients.Count; i++) ssh.StopControl(deadClients[i]);
            }
            for (int i = 0; i < probeIds.Count; i++) ProbeTunnel(probeIds[i]);
            for (int i = 0; i < reconnectIds.Count; i++) ScheduleReconnect(reconnectIds[i]);
            for (int i = 0; i < idleHosts.Count; i++)
            {
                string hid = idleHosts[i];
                Task.Run(async delegate
                {
                    try
                    {
                        await StopControlForHostAsync(hid).ConfigureAwait(false);
                        Locked(delegate
                        {
                            PersistLocked();
                            EmitState();
                        });
                    }
                    catch { }
                });
            }
        }

        private List<string> CheckIdleSessionsLocked()
        {
            var toStop = new List<string>();
            int idleMin = Settings.IdleMinutes;
            if (idleMin <= 0) return toStop;
            long now = NowMs();
            long threshold = (long)idleMin * 60000L;
            var snapshot = controls.ToList();
            for (int c = 0; c < snapshot.Count; c++)
            {
                string hid = snapshot[c].Key;
                var sess = snapshot[c].Value;
                if (sess == null || !ssh.CheckControl(sess.Client)) continue;
                var h = Hosts.FirstOrDefault(delegate(Host x) { return x.Id == hid; });
                if (h == null) continue;
                var hostTunnels = Tunnels.Where(delegate(Tunnel t) { return t.HostId == hid; }).ToList();
                if (hostTunnels.Any(delegate(Tunnel t) { return t.Status == "up"; })) continue;
                if (hostTunnels.Any(delegate(Tunnel t) { return t.Status == "down" && t.RetryEnabled; })) continue;
                if (pendingPrompt != null)
                {
                    if (pendingPrompt.Data != null && pendingPrompt.Data.HostId == hid) continue;
                    if (pendingPrompt.TunnelId != null)
                    {
                        var pt = Tunnels.FirstOrDefault(delegate(Tunnel t) { return t.Id == pendingPrompt.TunnelId; });
                        if (pt != null && pt.HostId == hid) continue;
                    }
                }
                long last;
                if (!lastActive.TryGetValue(hid, out last))
                {
                    if (!sessionStart.TryGetValue(hid, out last)) last = now;
                }
                if (now - last >= threshold)
                {
                    for (int i = 0; i < hostTunnels.Count; i++) LogEventLocked(hostTunnels[i].Id, "SSH 会话因空闲已自动释放");
                    lastActive[hid] = now;
                    Toast("已自动释放空闲会话：" + h.Name);
                    PersistLocked();
                    EmitState();
                    toStop.Add(hid);
                }
            }
            return toStop;
        }

        // ---------- probe ----------

        private void ProbeTunnel(string id)
        {
            int lp;
            string scheme;
            bool wantHttp;
            lock (gate)
            {
                var t = Tunnels.FirstOrDefault(delegate(Tunnel x) { return x.Id == id; });
                if (t == null || t.Status != "up") return;
                if (probing.Contains(id)) return;
                probing.Add(id);
                wantHttp = t.Probe == "pending" || DMValidation.IsWebPort(t.Rp);
                if (t.Web != null) scheme = t.Web.Scheme;
                else if (DMValidation.IsWebPort(t.Rp)) scheme = DMValidation.DefaultScheme(t.Rp);
                else scheme = "http";
                lp = t.Lp;
            }
            Task.Run(async delegate
            {
                ProbeResult res;
                try
                {
                    res = await ProbeService.Probe(lp, scheme, wantHttp).ConfigureAwait(false);
                }
                catch (Exception ex)
                {
                    res = new ProbeResult(false, false, scheme, "", 0, 0, ex.Message ?? "", false, true);
                }
                FinishProbe(id, res, wantHttp);
            });
        }

        private void FinishProbe(string id, ProbeResult p, bool wantHttp)
        {
            Locked(delegate
            {
                probing.Remove(id);
                int i = IndexOfTunnelLocked(id);
                if (i < 0 || Tunnels[i].Status != "up") return;
                if (!p.Alive)
                {
                    probeFailures.RecordFailure(id);
                    if (probeFailures.ShouldDisconnect(id))
                    {
                        probeFailures.Reset(id);
                        var dead = CloneTunnel(Tunnels[i]);
                        CancelForwardLocked(dead);
                        MarkDownLocked(i, "SSH 连接已断开");
                        PersistLocked();
                        EmitState();
                    }
                    else
                    {
                        PersistLocked();
                        EmitState();
                    }
                    return;
                }
                probeFailures.RecordSuccess(id);
                if (p.LatencyMs > 0) Tunnels[i].Ms = p.LatencyMs;
                bool wasPending = Tunnels[i].Probe == "pending";
                if (wantHttp)
                {
                    if (p.Web)
                    {
                        Tunnels[i].Probe = "done";
                        string scheme = (p.Scheme == "https" || p.Scheme == "http") ? p.Scheme : DMValidation.DefaultScheme(Tunnels[i].Rp);
                        string title = string.IsNullOrEmpty(p.Title) ? "网页服务" : p.Title;
                        int status = p.Status > 0 ? p.Status : 200;
                        Tunnels[i].Web = new WebInfo { Title = title, Scheme = scheme, Status = status };
                        if (wasPending) Toast("探测完成：网页服务");
                        string conclusion = "网页服务（" + scheme + " " + status + "）";
                        string last;
                        if (!lastProbeConclusion.TryGetValue(id, out last) || last != conclusion)
                        {
                            lastProbeConclusion[id] = conclusion;
                            LogEventLocked(id, "服务探测结论：" + conclusion);
                        }
                    }
                    else if (p.WebConclusive)
                    {
                        Tunnels[i].Probe = "done";
                        Tunnels[i].Web = null;
                        if (wasPending) Toast("探测完成：非网页服务（TCP）");
                        string conclusion = "非网页服务（TCP）";
                        string last;
                        if (!lastProbeConclusion.TryGetValue(id, out last) || last != conclusion)
                        {
                            lastProbeConclusion[id] = conclusion;
                            LogEventLocked(id, "服务探测结论：" + conclusion);
                        }
                    }
                    else
                    {
                        // Inconclusive (timeout): leave probe pending for the next heartbeat.
                    }
                }
                else
                {
                    Tunnels[i].Probe = "done";
                    string conclusion = "TCP 端口可达";
                    string last;
                    if (!lastProbeConclusion.TryGetValue(id, out last) || last != conclusion)
                    {
                        lastProbeConclusion[id] = conclusion;
                        LogEventLocked(id, "服务探测结论：" + conclusion);
                    }
                }
                PersistLocked();
                EmitState();
            });
        }

        // ---------- user commands ----------

        public virtual void SendHeartbeat(string id)
        {
            bool doProbe = false;
            Locked(delegate
            {
                int i = IndexOfTunnelLocked(id);
                if (i < 0) return;
                if (Tunnels[i].Status == "up")
                {
                    Toast("正在发送心跳");
                    Tunnels[i].Hb = 0;
                    doProbe = true;
                }
                else
                {
                    Toast("隧道运行中才能发送心跳");
                }
            });
            if (doProbe)
            {
                ProbeTunnel(id);
                EmitState();
            }
        }

        public virtual Task ReconnectNowAsync(string id)
        {
            return Task.Run(async delegate
            {
                bool exists = false;
                bool isUp = false;
                bool isBusy = false;
                lock (gate)
                {
                    var t = Tunnels.FirstOrDefault(delegate(Tunnel x) { return x.Id == id; });
                    if (t == null) return;
                    exists = true;
                    isUp = t.Status == "up";
                    isBusy = busy.Contains(id);
                }
                if (!exists) return;
                if (isUp)
                {
                    SendHeartbeat(id);
                    return;
                }
                if (isBusy)
                {
                    Locked(delegate { Toast("隧道正忙，请稍后再试"); });
                    return;
                }
                lock (gate)
                {
                    int i = IndexOfTunnelLocked(id);
                    if (i >= 0) Tunnels[i].RetryIn = 0;
                }
                await AttemptReconnectAsync(id, true).ConfigureAwait(false);
            });
        }

        public virtual void ToggleRetry(string id, bool enabled)
        {
            Locked(delegate
            {
                int i = IndexOfTunnelLocked(id);
                if (i < 0) return;
                Tunnels[i].RetryEnabled = enabled;
                if (Tunnels[i].Status == "down")
                {
                    if (enabled)
                    {
                        if (Tunnels[i].Retries <= 0) Tunnels[i].Retries = 1;
                        Tunnels[i].RetryIn = DMValidation.BackoffFor(Tunnels[i].Retries);
                    }
                    else
                    {
                        Tunnels[i].RetryIn = 0;
                    }
                }
                PersistLocked();
                EmitState();
            });
        }

        public virtual Task BatchStartAsync()
        {
            return BatchStartCoreAsync(null);
        }

        private Task BatchStartCoreAsync(List<string> ids)
        {
            return Task.Run(async delegate
            {
                List<string> targets;
                lock (gate)
                {
                    if (ids != null)
                    {
                        targets = ids.Where(delegate(string id)
                        {
                            var t = Tunnels.FirstOrDefault(delegate(Tunnel x) { return x.Id == id; });
                            return t == null || t.Status != "up";
                        }).ToList();
                    }
                    else
                    {
                        targets = Tunnels.Where(delegate(Tunnel t) { return t.Status != "up"; }).Select(delegate(Tunnel t) { return t.Id; }).ToList();
                    }
                }
                if (targets.Count == 0)
                {
                    Locked(delegate { Toast("所有隧道都已连接"); });
                    return;
                }
                int ok = 0;
                int fail = 0;
                for (int i = 0; i < targets.Count; i++)
                {
                    bool r = await StartTunnelCoreAsync(targets[i], true).ConfigureAwait(false);
                    if (r) ok++; else fail++;
                }
                string msg = null;
                if (ok > 0 && fail == 0) msg = "已启动 " + ok + " 条隧道";
                else if (ok > 0 && fail > 0) msg = "已启动 " + ok + " 条，" + fail + " 条失败";
                else if (fail > 0) msg = "启动失败，请打开隧道查看原因";
                else msg = "没有需要启动的隧道";
                Locked(delegate { Toast(msg); });
            });
        }

        public virtual void BatchStop()
        {
            Locked(delegate
            {
                int n = 0;
                var ids = Tunnels.Select(delegate(Tunnel t) { return t.Id; }).ToList();
                for (int i = 0; i < ids.Count; i++)
                {
                    int idx = IndexOfTunnelLocked(ids[i]);
                    if (idx >= 0 && Tunnels[idx].Status != "off")
                    {
                        StopTunnelInternalLocked(ids[i]);
                        n++;
                    }
                }
                PersistLocked();
                EmitState();
                Toast(n > 0 ? "已停止 " + n + " 条隧道" : "没有正在运行的隧道");
            });
        }

        public virtual Task RestoreLastAsync()
        {
            return Task.Run(async delegate
            {
                List<string> ids;
                lock (gate)
                {
                    ids = Tunnels.Where(delegate(Tunnel t) { return t.LastUp && t.Status != "up"; }).Select(delegate(Tunnel t) { return t.Id; }).ToList();
                }
                if (ids.Count == 0) return;
                await BatchStartCoreAsync(ids).ConfigureAwait(false);
            });
        }
    }
}
