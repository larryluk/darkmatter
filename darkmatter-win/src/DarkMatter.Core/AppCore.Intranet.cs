using System;
using System.Linq;
using System.Threading.Tasks;

namespace DarkMatter.Core
{
    /// <summary>
    /// Intranet web services: directly probed by HTTP(S), never over SSH, with no credentials,
    /// no forwarding, no heartbeat and no sessions.
    /// </summary>
    public partial class AppCore
    {
        public static string IntranetValidationError(string host, int port)
        {
            var h = (host ?? "").Trim();
            if (h.Length == 0) return "请填写远程主机 IP";
            if (!DMValidation.IsValidIntranetHost(h)) return "请输入有效的 IP 或域名";
            if (port < 1 || port > 65535) return "端口需为 1 到 65535 之间的整数";
            return null;
        }

        private bool IntranetDuplicateLocked(string host, int port)
        {
            var h = (host ?? "").Trim();
            return Intranet.Any(delegate(IntranetService x)
            {
                return x != null && x.Port == port && string.Equals(x.Host ?? "", h, StringComparison.OrdinalIgnoreCase);
            });
        }

        private void FailIntranetLocked(string message)
        {
            Toast(message);
            Emit(new IntranetAddedEvent { Ok = false, Error = message });
        }

        public virtual Task AddIntranetAsync(string host, int port)
        {
            return Task.Run(async delegate
            {
                string cleanHost = (host ?? "").Trim();
                string invalid = IntranetValidationError(cleanHost, port);
                if (invalid != null)
                {
                    Locked(delegate { FailIntranetLocked(invalid); });
                    return;
                }
                bool dup = false;
                lock (gate) { dup = IntranetDuplicateLocked(cleanHost, port); }
                if (dup)
                {
                    Locked(delegate { FailIntranetLocked("该内网地址已存在"); });
                    return;
                }

                IntranetProbeResult probe;
                try { probe = await ProbeService.ProbeIntranetAsync(cleanHost, port).ConfigureAwait(false); }
                catch (Exception) { probe = new IntranetProbeResult { Ok = false, Error = "无法连接该地址，请检查 IP 和端口" }; }
                if (probe == null || !probe.Ok)
                {
                    string msg = (probe != null && !string.IsNullOrEmpty(probe.Error)) ? probe.Error : "无法连接该地址，请检查 IP 和端口";
                    Locked(delegate { FailIntranetLocked(msg); });
                    return;
                }

                Locked(delegate
                {
                    if (IntranetDuplicateLocked(cleanHost, port))
                    {
                        FailIntranetLocked("该内网地址已存在");
                        return;
                    }
                    var item = new IntranetService
                    {
                        Id = DMValidation.NewId("i"),
                        Host = cleanHost,
                        Port = port,
                        Scheme = probe.Scheme == "https" ? "https" : "http",
                        Title = string.IsNullOrEmpty(probe.Title) ? "网页服务" : probe.Title
                    };
                    Intranet.Add(item);
                    PersistLocked();
                    EmitState();
                    Toast("已添加内网网页");
                    Emit(new IntranetAddedEvent { Ok = true, Id = item.Id, Error = null });
                });
            });
        }

        public virtual void DeleteIntranet(string id)
        {
            Locked(delegate
            {
                int removed = Intranet.RemoveAll(delegate(IntranetService x) { return x != null && x.Id == id; });
                if (removed <= 0) return;
                PersistLocked();
                EmitState();
                Toast("已删除内网网页");
            });
        }
    }
}
