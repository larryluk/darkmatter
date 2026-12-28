using System;
using System.Linq;
using System.Threading.Tasks;

namespace DarkMatter.Core
{
    public partial class AppCore
    {
        public virtual Task AddTunnelAsync(string hostId, string rhost, int rp, int lp, bool lan)
        {
            return AddTunnelAsync(hostId, rhost, rp, lp, lan, "");
        }

        public virtual Task AddTunnelAsync(string hostId, string rhost, int rp, int lp, bool lan, string name)
        {
            return Task.Run(async delegate
            {
                string newTunnelId = null;
                Locked(delegate
                {
                    if (Hosts.FirstOrDefault(delegate(Host h) { return h.Id == hostId; }) == null ||
                        rp < 1 || rp > 65535 || lp < 1 || lp > 65535)
                    {
                        Emit(new TunnelAddedEvent { Ok = false, Error = "映射参数无效" });
                        return;
                    }
                    string rh = (rhost ?? "").Trim();
                    if (!DMValidation.IsValidRemoteHost(rh))
                    {
                        string msg = "请输入有效的 IP 或域名，留空则为 127.0.0.1";
                        Toast(msg);
                        Emit(new TunnelAddedEvent { Ok = false, Error = msg });
                        return;
                    }
                    if (Tunnels.Any(delegate(Tunnel x) { return x.Lp == lp; }))
                    {
                        string msg = "本地端口 " + lp + " 已被占用";
                        Toast(msg);
                        Emit(new TunnelAddedEvent { Ok = false, Error = msg });
                        return;
                    }
                    string eff = DMValidation.EffectiveRemoteHost(rh);
                    if (Tunnels.Any(delegate(Tunnel x)
                    {
                        return x.HostId == hostId && DMValidation.EffectiveRemoteHost(x.Rhost) == eff && x.Rp == rp;
                    }))
                    {
                        string msg = "远程端口 " + rp + " 已有映射";
                        Toast(msg);
                        Emit(new TunnelAddedEvent { Ok = false, Error = msg });
                        return;
                    }
                    if (!NetUtil.IsLocalPortFree(lp, lan))
                    {
                        string msg = "本地端口已被占用，请更换本地端口";
                        Toast(msg);
                        Emit(new TunnelAddedEvent { Ok = false, Error = msg });
                        return;
                    }
                    var t = new Tunnel
                    {
                        Id = DMValidation.NewId("t"),
                        HostId = hostId,
                        Name = (name ?? "").Trim(),
                        Rp = rp,
                        Lp = lp,
                        Rhost = rh,
                        Lan = lan,
                        RetryEnabled = Settings.AutoReconnect
                    };
                    Tunnels.Add(t);
                    PersistLocked();
                    EmitState();
                    Toast("隧道已开启，正在探测服务");
                    Emit(new TunnelAddedEvent { Ok = true, Error = null });
                    newTunnelId = t.Id;
                });
                if (newTunnelId != null)
                {
                    await StartTunnelCoreAsync(newTunnelId, true).ConfigureAwait(false);
                }
            });
        }

        public virtual void DeleteTunnel(string id)
        {
            Locked(delegate
            {
                StopTunnelInternalLocked(id);
                eventLog.Remove(id);
                lastProbeConclusion.Remove(id);
                Tunnels.RemoveAll(delegate(Tunnel t) { return t.Id == id; });
                PersistLocked();
                EmitState();
                Toast("已删除映射");
            });
        }

        public virtual void RenameTunnel(string id, string name)
        {
            Locked(delegate
            {
                int i = IndexOfTunnelLocked(id);
                if (i < 0) return;
                Tunnels[i].Name = (name ?? "").Trim();
                PersistLocked();
                EmitState();
            });
        }
    }
}
