using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace DarkMatter.Core
{
    public partial class AppCore
    {
        public virtual void EditHost(string hostId)
        {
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
                Emit(new HostEditEvent { Form = draft });
            });
        }

        public virtual Task SaveHostEditAsync(HostFormData form)
        {
            return Task.Run(async delegate
            {
                bool wasUp = false;
                string hid = null;
                Locked(delegate
                {
                    if (form == null || string.IsNullOrEmpty(form.EditingId)) return;
                    int idx = Hosts.FindIndex(delegate(Host x) { return x.Id == form.EditingId; });
                    if (idx < 0) return;
                    var old = Hosts[idx];
                    wasUp = old.Up;
                    var h = CloneHost(old);
                    h.Name = (form.Name ?? "").Trim();
                    h.Addr = (form.Addr ?? "").Trim();
                    h.Port = form.Port;
                    h.User = (form.User ?? "").Trim();
                    h.Auth = form.Auth;
                    h.KeyId = form.Auth == "key" ? (form.KeyId ?? "") : "";
                    if (h.Addr != old.Addr || h.Port != old.Port)
                    {
                        h.HostKeyFingerprint = null;
                        h.HostKeyType = null;
                        h.HostKeyData = null;
                    }
                    if (h.Auth == "password") SetHostPasswordLocked(h.Id, form.Password ?? "");
                    else SetHostPasswordLocked(h.Id, "");
                    Hosts[idx] = h;
                    hid = h.Id;
                });
                if (hid == null) return;
                if (wasUp)
                {
                    Locked(delegate { StopAllTunnelsForHostLocked(hid); });
                    await StopControlForHostAsync(hid).ConfigureAwait(false);
                }
                Locked(delegate
                {
                    PersistLocked();
                    EmitState();
                    Toast(wasUp ? "已保存，请重新连接主机" : "主机信息已保存");
                });
            });
        }

        /// <summary>Saves a new host (or delegates to the edit path) without connecting.</summary>
        public virtual Task SaveHostAsync(HostFormData form)
        {
            if (form == null) return Task.FromResult(0);
            if (!string.IsNullOrEmpty(form.EditingId)) return SaveHostEditAsync(form);
            return Task.Run(delegate
            {
                Locked(delegate
                {
                    string name = (form.Name ?? "").Trim();
                    string addr = (form.Addr ?? "").Trim();
                    string user = (form.User ?? "").Trim();
                    int port = form.Port;
                    if (name.Length == 0 || addr.Length == 0 || user.Length == 0 || port < 1 || port > 65535)
                    {
                        Toast("请填写完整的主机信息");
                        return;
                    }
                    var dup = Hosts.FirstOrDefault(delegate(Host h) { return h.Addr == addr && h.Port == port && h.User == user; });
                    if (dup != null)
                    {
                        Toast("已存在相同主机");
                        return;
                    }
                    var created = new Host
                    {
                        Id = DMValidation.NewId("h"),
                        Name = name,
                        Addr = addr,
                        Port = port,
                        User = user,
                        Auth = string.IsNullOrEmpty(form.Auth) ? "password" : form.Auth,
                        KeyId = form.Auth == "key" ? (form.KeyId ?? "") : "",
                        Up = false
                    };
                    Hosts.Add(created);
                    if (created.Auth == "password") SetHostPasswordLocked(created.Id, form.Password ?? "");
                    else SetHostPasswordLocked(created.Id, "");
                    PersistLocked();
                    EmitState();
                    Toast("主机已保存");
                });
            });
        }

        public virtual Task DeleteHostAsync(string hostId)
        {
            return Task.Run(async delegate
            {
                Locked(delegate
                {
                    var tunnelIds = Tunnels.Where(delegate(Tunnel t) { return t.HostId == hostId; }).Select(delegate(Tunnel t) { return t.Id; }).ToList();
                    for (int i = 0; i < tunnelIds.Count; i++)
                    {
                        StopTunnelInternalLocked(tunnelIds[i]);
                        eventLog.Remove(tunnelIds[i]);
                        lastProbeConclusion.Remove(tunnelIds[i]);
                    }
                    Tunnels.RemoveAll(delegate(Tunnel t) { return t.HostId == hostId; });
                    ClearSessionRuntimeLocked(hostId);
                    SetHostPasswordLocked(hostId, "");
                    Hosts.RemoveAll(delegate(Host h) { return h.Id == hostId; });
                });
                await StopControlForHostAsync(hostId).ConfigureAwait(false);
                Locked(delegate
                {
                    PersistLocked();
                    EmitState();
                    Toast("已删除主机");
                });
            });
        }

        public virtual void AnswerHostKey(string id, bool trust)
        {
            string startTunnelId = null;
            Locked(delegate
            {
                var p = pendingPrompt;
                if (p == null || p.Data == null || p.Data.Id != id) return;
                pendingPrompt = null;
                if (p.Data.Purpose == "connect")
                {
                    if (trust)
                    {
                        if (p.ConnectSessionId != null && connectSession != null && connectSession.Id == p.ConnectSessionId)
                        {
                            connectSession.TrustInfo = p.Info;
                            ResumeWaiterLocked(true);
                        }
                        else
                        {
                            ResumeWaiterLocked(false);
                        }
                    }
                    else
                    {
                        ResumeWaiterLocked(false);
                    }
                    Emit(new HostKeyResolvedEvent());
                    return;
                }
                if (trust)
                {
                    string hid = string.IsNullOrEmpty(p.Data.HostId) ? null : p.Data.HostId;
                    if (hid != null)
                    {
                        int idx = Hosts.FindIndex(delegate(Host h) { return h.Id == hid; });
                        if (idx >= 0)
                        {
                            Hosts[idx].HostKeyFingerprint = p.Info.Fingerprint;
                            Hosts[idx].HostKeyType = p.Info.KeyType;
                            Hosts[idx].HostKeyData = p.Info.KeyData;
                            PersistLocked();
                            EmitState();
                        }
                    }
                }
                else if (p.TunnelId != null)
                {
                    int i = IndexOfTunnelLocked(p.TunnelId);
                    if (i >= 0)
                    {
                        Tunnels[i].RetryIn = 0;
                        EmitState();
                    }
                }
                Emit(new HostKeyResolvedEvent());
                if (trust && p.TunnelId != null) startTunnelId = p.TunnelId;
            });
            if (startTunnelId != null)
            {
                string tid = startTunnelId;
                Task.Run(async delegate
                {
                    try { await StartTunnelCoreAsync(tid, false).ConfigureAwait(false); }
                    catch { }
                });
            }
        }
    }
}
