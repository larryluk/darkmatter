using System;
using System.Collections.Generic;
using System.Globalization;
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
        /// <summary>Test seam: local IPv4 addresses used to derive the /24 scan ranges.</summary>
        public Func<List<string>> IntranetSyncAddresses { get; set; }
        /// <summary>Test seam: replaces the SSH host-key fingerprint scan over subnets x IPs x ports.</summary>
        public Func<List<string>, List<int>, List<IntranetScanDiscovery>> IntranetSyncScanner { get; set; }
        /// <summary>Test seam: replaces the direct HTTP(S) intranet probe used by the sync.</summary>
        public Func<string, int, Task<IntranetProbeResult>> IntranetSyncProbe { get; set; }

        private bool intranetSyncing;

        private sealed class IntranetSyncPlan
        {
            public string HostId;
            public string TunnelId;
            public string TargetHost;
            public int TargetPort;
            public string Scheme;
            public string Title;
        }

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
            return AddIntranetAsync(host, port, "");
        }

        public virtual Task AddIntranetAsync(string host, int port, string name)
        {
            return Task.Run(async delegate
            {
                string cleanHost = (host ?? "").Trim();
                string cleanName = (name ?? "").Trim();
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
                        Title = string.IsNullOrEmpty(probe.Title) ? "网页服务" : probe.Title,
                        Name = cleanName,
                        SourceHostId = "",
                        SourceTunnelId = ""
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

        // ---------- sync intranet web services from saved hosts + tunnels ----------

        private List<IntranetScanDiscovery> DefaultIntranetScan(List<string> subnets, List<int> ports)
        {
            return IntranetSync.Scan(subnets, ports, delegate(string ip, int port, double timeout)
            {
                try
                {
                    var info = ssh.FetchHostKey(ip, port, timeout);
                    return info == null ? null : info.Fingerprint;
                }
                catch
                {
                    return null;
                }
            });
        }

        private Task<IntranetProbeResult> DefaultIntranetProbeAsync(string host, int port)
        {
            return ProbeService.ProbeIntranetAsync(host, port);
        }

        /// <summary>Display names of intranet services sourced from one host; caller holds gate.</summary>
        private List<string> IntranetNamesForHostLocked(string hostId)
        {
            var names = new List<string>();
            if (string.IsNullOrEmpty(hostId)) return names;
            for (int i = 0; i < Intranet.Count; i++)
            {
                var svc = Intranet[i];
                if (svc == null || !string.Equals(svc.SourceHostId ?? "", hostId, StringComparison.Ordinal)) continue;
                string n = DMDisplayNames.IntranetDisplayName(svc, Tunnels);
                if (!names.Contains(n)) names.Add(n);
            }
            return names;
        }

        /// <summary>
        /// Scans the local /24s for saved hosts' SSH host-key fingerprints, then creates/updates
        /// intranet web services for the matched hosts' tunnels via direct HTTP(S) probes.
        /// Never deletes unscanned services, never mutates hosts/tunnels, never authenticates.
        /// </summary>
        public virtual async Task SyncIntranetAsync()
        {
            bool busy = false;
            lock (gate)
            {
                if (intranetSyncing) busy = true;
                else intranetSyncing = true;
            }
            if (busy)
            {
                // A sync is already running: emit a distinguishable final event instead of returning
                // silently, so a UI that re-entered (e.g. after WebView reload) never stays in the
                // scanning state. Do not reset intranetSyncing here; the in-flight sync owns it.
                Emit(new IntranetSyncEvent { Done = true, Ok = false, Error = IntranetSync.BusyMessage });
                return;
            }

            var matches = new List<IntranetSyncMatch>();
            string error = null;
            bool ok = true;
            int added = 0;
            int updated = 0;
            int discovered = 0;

            try
            {
                Emit(new IntranetSyncEvent { Done = false, Ok = true, Matches = new List<IntranetSyncMatch>() });

                List<Host> hosts;
                List<Tunnel> tunnels;
                lock (gate)
                {
                    hosts = Hosts.Select(CloneHost).ToList();
                    tunnels = Tunnels.Select(CloneTunnel).ToList();
                }

                var trusted = IntranetSync.TrustedHosts(hosts);
                if (trusted.Count == 0)
                {
                    ok = false;
                    error = IntranetSync.NoTrustedHostsMessage;
                }
                else
                {
                    var ports = IntranetSync.CollectPorts(trusted);
                    var subnets = IntranetSyncAddresses != null
                        ? IntranetSync.DeriveSubnets(IntranetSyncAddresses())
                        : IntranetSync.LocalSubnets();
                    if (subnets.Count == 0)
                    {
                        ok = false;
                        error = IntranetSync.NoSubnetsMessage;
                    }
                    else
                    {
                        List<IntranetScanDiscovery> discoveries = new List<IntranetScanDiscovery>();
                        if (ports.Count > 0)
                        {
                            var scanner = IntranetSyncScanner ?? DefaultIntranetScan;
                            try
                            {
                                discoveries = await Task.Run(delegate { return scanner(subnets, ports); }).ConfigureAwait(false);
                            }
                            catch (Exception)
                            {
                                discoveries = new List<IntranetScanDiscovery>();
                            }
                        }
                        matches = IntranetSync.MatchHosts(trusted, discoveries ?? new List<IntranetScanDiscovery>());

                        if (matches.Count > 0)
                        {
                            var probe = IntranetSyncProbe ?? DefaultIntranetProbeAsync;
                            var planned = new List<IntranetSyncPlan>();
                            var seenTargets = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                            for (int mi = 0; mi < matches.Count; mi++)
                            {
                                var match = matches[mi];
                                Host h = null;
                                for (int i = 0; i < hosts.Count; i++)
                                {
                                    if (hosts[i] != null && hosts[i].Id == match.HostId) { h = hosts[i]; break; }
                                }
                                if (h == null) continue;
                                for (int ti = 0; ti < tunnels.Count; ti++)
                                {
                                    var t = tunnels[ti];
                                    if (t == null || t.HostId != h.Id) continue;
                                    string targetHost = IntranetSync.ResolveTargetHost(h, t, match.Ip);
                                    int targetPort = t.Rp;
                                    string targetKey = (targetHost ?? "").ToLowerInvariant() + ":" + targetPort.ToString(CultureInfo.InvariantCulture);
                                    if (!seenTargets.Add(targetKey)) continue;

                                    IntranetProbeResult pr;
                                    try { pr = await probe(targetHost, targetPort).ConfigureAwait(false); }
                                    catch (Exception) { pr = null; }
                                    if (pr == null || !pr.Ok) continue;

                                    string scheme = pr.Scheme == "https" ? "https" : "http";
                                    string title = !string.IsNullOrEmpty(pr.Title)
                                        ? pr.Title
                                        : (t.Web != null ? (t.Web.Title ?? "") : "");
                                    planned.Add(new IntranetSyncPlan
                                    {
                                        HostId = h.Id,
                                        TunnelId = t.Id,
                                        TargetHost = targetHost,
                                        TargetPort = targetPort,
                                        Scheme = scheme,
                                        Title = title
                                    });
                                }
                            }

                            discovered = planned.Count;
                            if (planned.Count > 0)
                            {
                                Locked(delegate
                                {
                                    for (int i = 0; i < planned.Count; i++)
                                    {
                                        var p = planned[i];
                                        IntranetService byTunnel = null;
                                        for (int k = 0; k < Intranet.Count; k++)
                                        {
                                            var x = Intranet[k];
                                            if (x != null && x.SourceTunnelId == p.TunnelId) { byTunnel = x; break; }
                                        }
                                        if (byTunnel != null)
                                        {
                                            bool changed = false;
                                            if (!string.Equals(byTunnel.Host ?? "", p.TargetHost ?? "", StringComparison.Ordinal)) { byTunnel.Host = p.TargetHost; changed = true; }
                                            if (byTunnel.Port != p.TargetPort) { byTunnel.Port = p.TargetPort; changed = true; }
                                            if (!string.Equals(byTunnel.Scheme ?? "", p.Scheme, StringComparison.Ordinal)) { byTunnel.Scheme = p.Scheme; changed = true; }
                                            if (!string.Equals(byTunnel.Title ?? "", p.Title ?? "", StringComparison.Ordinal)) { byTunnel.Title = p.Title; changed = true; }
                                            if (!string.Equals(byTunnel.SourceHostId ?? "", p.HostId ?? "", StringComparison.Ordinal)) { byTunnel.SourceHostId = p.HostId; changed = true; }
                                            if (changed) updated++;
                                            continue;
                                        }

                                        IntranetService byAddress = null;
                                        for (int k = 0; k < Intranet.Count; k++)
                                        {
                                            var x = Intranet[k];
                                            if (x == null) continue;
                                            if (x.Port != p.TargetPort) continue;
                                            if (!string.Equals((x.Host ?? "").Trim(), (p.TargetHost ?? "").Trim(), StringComparison.OrdinalIgnoreCase)) continue;
                                            byAddress = x;
                                            break;
                                        }
                                        if (byAddress != null)
                                        {
                                            bool changed = false;
                                            if (!string.Equals(byAddress.SourceHostId ?? "", p.HostId ?? "", StringComparison.Ordinal)) { byAddress.SourceHostId = p.HostId; changed = true; }
                                            if (!string.Equals(byAddress.SourceTunnelId ?? "", p.TunnelId ?? "", StringComparison.Ordinal)) { byAddress.SourceTunnelId = p.TunnelId; changed = true; }
                                            if (!string.Equals(byAddress.Scheme ?? "", p.Scheme, StringComparison.Ordinal)) { byAddress.Scheme = p.Scheme; changed = true; }
                                            if (!string.Equals(byAddress.Title ?? "", p.Title ?? "", StringComparison.Ordinal)) { byAddress.Title = p.Title; changed = true; }
                                            if (changed) updated++;
                                            continue;
                                        }

                                        Intranet.Add(new IntranetService
                                        {
                                            Id = DMValidation.NewId("i"),
                                            Host = p.TargetHost,
                                            Port = p.TargetPort,
                                            Scheme = p.Scheme,
                                            Title = p.Title,
                                            Name = "",
                                            SourceHostId = p.HostId,
                                            SourceTunnelId = p.TunnelId
                                        });
                                        added++;
                                    }

                                    if (added > 0 || updated > 0)
                                    {
                                        PersistLocked();
                                        EmitState();
                                    }
                                });
                            }
                        }
                    }
                }
            }
            catch (Exception)
            {
                ok = false;
                error = IntranetSync.SyncFailedMessage;
                matches = new List<IntranetSyncMatch>();
                added = 0;
                updated = 0;
                discovered = 0;
            }
            finally
            {
                lock (gate) { intranetSyncing = false; }
            }

            if (matches.Count > 0)
            {
                lock (gate)
                {
                    for (int mi = 0; mi < matches.Count; mi++)
                    {
                        matches[mi].Names = IntranetNamesForHostLocked(matches[mi].HostId);
                    }
                }
            }

            Emit(new IntranetSyncEvent
            {
                Done = true,
                Ok = ok,
                Error = error,
                Matched = matches.Count,
                Added = added,
                Updated = updated,
                Discovered = discovered,
                Matches = matches
            });
        }
    }
}
