using System;
using System.Collections.Generic;
using System.Globalization;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Threading;

namespace DarkMatter.Core
{
    /// <summary>One SSH host key fingerprint discovered while scanning an intranet /24.</summary>
    public sealed class IntranetScanDiscovery
    {
        public string Ip { get; set; } = "";
        public int Port { get; set; }
        public string Fingerprint { get; set; } = "";
    }

    /// <summary>Match between a saved (trusted) host and a discovered intranet device IP.</summary>
    public class IntranetSyncMatch
    {
        public string HostId { get; set; } = "";
        public string HostName { get; set; } = "";
        public string Ip { get; set; } = "";
        /// <summary>Display names of the intranet services sourced from this host (macOS servicesByHost parity).</summary>
        public List<string> Names { get; set; } = new List<string>();
    }

    /// <summary>
    /// Pure helpers for the intranet web-service sync: trusted host / port derivation, local /24
    /// derivation, fingerprint matching and direct target resolution. UI-agnostic and testable.
    /// </summary>
    public static class IntranetSync
    {
        /// <summary>Re-entry message parity with macOS IntranetSync.busyMessage: returned immediately when a sync is already running so the UI never stays in the scanning state.</summary>
        public const string BusyMessage = "内网同步正在进行中，请稍候…";

        // 单一文案来源：以下字面量与 macOS IntranetSync.noTrustedMessage/noSubnetMessage、
        // Android IntranetSyncLogic.MSG_*、HarmonyOS INTRANET_SYNC_MSG_* 逐字一致；
        // 改动任一处需同步四端并把各自测试的字面量断言一起更新。
        public const string NoTrustedHostsMessage = "没有已信任指纹的主机，请先连接一次主机确认指纹";
        public const string NoSubnetsMessage = "未找到可扫描的内网网段";
        public const string SyncFailedMessage = "同步失败，请重试";

        public const int MaxPorts = 16;
        public const int MaxSubnets = 8;
        public const int ScanConcurrency = 48;
        public const double HandshakeTimeoutSeconds = 1.0;

        public static List<Host> TrustedHosts(IEnumerable<Host> hosts)
        {
            var list = new List<Host>();
            if (hosts == null) return list;
            foreach (var h in hosts)
            {
                if (h == null) continue;
                if (string.IsNullOrWhiteSpace(h.HostKeyFingerprint)) continue;
                list.Add(h);
            }
            return list;
        }

        public static List<int> CollectPorts(IEnumerable<Host> trustedHosts)
        {
            // Always probe the standard SSH port so saved hosts reached via external port
            // forwarding (e.g. cpolar/NAT) can still be recognised on the LAN.
            var ports = new List<int> { 22 };
            var seen = new HashSet<int> { 22 };
            if (trustedHosts == null) return ports;
            foreach (var h in trustedHosts)
            {
                if (h == null) continue;
                if (ports.Count >= MaxPorts) break;
                if (h.Port < 1 || h.Port > 65535) continue;
                if (!seen.Add(h.Port)) continue;
                ports.Add(h.Port);
            }
            return ports;
        }

        /// <summary>Excludes 0/8, 127/8, 169.254/16, multicast (224/4) and reserved/broadcast addresses.</summary>
        public static bool IsScannableIPv4(IPAddress address)
        {
            if (address == null || address.AddressFamily != AddressFamily.InterNetwork) return false;
            var b = address.GetAddressBytes();
            if (b == null || b.Length != 4) return false;
            if (b[0] == 0) return false;
            if (b[0] == 127) return false;
            if (b[0] == 169 && b[1] == 254) return false;
            if (b[0] >= 224) return false;
            return true;
        }

        /// <summary>Derives unique, string-sorted /24 prefixes (a.b.c) from local IPv4 addresses, max 8.</summary>
        public static List<string> DeriveSubnets(IEnumerable<string> localIPv4Addresses)
        {
            var set = new HashSet<string>(StringComparer.Ordinal);
            if (localIPv4Addresses != null)
            {
                foreach (var raw in localIPv4Addresses)
                {
                    IPAddress addr;
                    if (!IPAddress.TryParse((raw ?? "").Trim(), out addr)) continue;
                    if (!IsScannableIPv4(addr)) continue;
                    var b = addr.GetAddressBytes();
                    set.Add(b[0].ToString(CultureInfo.InvariantCulture) + "." + b[1].ToString(CultureInfo.InvariantCulture) + "." + b[2].ToString(CultureInfo.InvariantCulture));
                }
            }
            var list = new List<string>(set);
            list.Sort(StringComparer.Ordinal);
            if (list.Count > MaxSubnets) list = list.GetRange(0, MaxSubnets);
            return list;
        }

        /// <summary>Local UP, non-loopback IPv4 interfaces' /24 prefixes.</summary>
        public static List<string> LocalSubnets()
        {
            var addresses = new List<string>();
            try
            {
                NetworkInterface[] nics;
                try { nics = NetworkInterface.GetAllNetworkInterfaces(); }
                catch { nics = null; }
                if (nics != null)
                {
                    foreach (var nic in nics)
                    {
                        try
                        {
                            if (nic == null) continue;
                            if (nic.OperationalStatus != OperationalStatus.Up) continue;
                            if (nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                            var props = nic.GetIPProperties();
                            if (props == null) continue;
                            foreach (var ua in props.UnicastAddresses)
                            {
                                if (ua == null || ua.Address == null) continue;
                                if (ua.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                                addresses.Add(ua.Address.ToString());
                            }
                        }
                        catch { }
                    }
                }
            }
            catch { }
            return DeriveSubnets(addresses);
        }

        /// <summary>Expands each /24 prefix (a.b.c) into a.b.c.1 .. a.b.c.254 (local IP included).</summary>
        public static List<string> ExpandIps(IEnumerable<string> subnets)
        {
            var list = new List<string>();
            if (subnets == null) return list;
            foreach (var raw in subnets)
            {
                var prefix = (raw ?? "").Trim();
                if (prefix.Length == 0) continue;
                for (int i = 1; i <= 254; i++)
                {
                    list.Add(prefix + "." + i.ToString(CultureInfo.InvariantCulture));
                }
            }
            return list;
        }

        private sealed class ScanTarget
        {
            public string Ip;
            public int Port;
        }

        /// <summary>Bounded-concurrency host-key fingerprint probe over subnets x IPs x ports.</summary>
        public static List<IntranetScanDiscovery> Scan(List<string> subnets, List<int> ports,
            Func<string, int, double, string> fetchFingerprint,
            int concurrency = ScanConcurrency,
            double timeoutSeconds = HandshakeTimeoutSeconds)
        {
            var results = new List<IntranetScanDiscovery>();
            if (fetchFingerprint == null) return results;
            var ips = ExpandIps(subnets);
            if (ips.Count == 0 || ports == null || ports.Count == 0) return results;

            var targets = new List<ScanTarget>();
            for (int i = 0; i < ips.Count; i++)
            {
                for (int j = 0; j < ports.Count; j++)
                {
                    targets.Add(new ScanTarget { Ip = ips[i], Port = ports[j] });
                }
            }
            if (targets.Count == 0) return results;

            int workers = Math.Max(1, Math.Min(concurrency <= 0 ? ScanConcurrency : concurrency, targets.Count));
            int next = -1;
            var resultsGate = new object();
            var threads = new List<Thread>();
            for (int w = 0; w < workers; w++)
            {
                var th = new Thread(delegate()
                {
                    while (true)
                    {
                        int idx = Interlocked.Increment(ref next);
                        if (idx >= targets.Count) break;
                        var target = targets[idx];
                        string fp = null;
                        try { fp = fetchFingerprint(target.Ip, target.Port, timeoutSeconds); }
                        catch { fp = null; }
                        if (string.IsNullOrEmpty(fp)) continue;
                        lock (resultsGate)
                        {
                            results.Add(new IntranetScanDiscovery { Ip = target.Ip, Port = target.Port, Fingerprint = fp });
                        }
                    }
                });
                th.IsBackground = true;
                threads.Add(th);
                th.Start();
            }
            for (int i = 0; i < threads.Count; i++) threads[i].Join();
            return results;
        }

        public static int CompareIPv4(string a, string b)
        {
            IPAddress x, y;
            if (!IPAddress.TryParse((a ?? "").Trim(), out x) || !IPAddress.TryParse((b ?? "").Trim(), out y) ||
                x.AddressFamily != AddressFamily.InterNetwork || y.AddressFamily != AddressFamily.InterNetwork)
            {
                return string.CompareOrdinal(a ?? "", b ?? "");
            }
            var xb = x.GetAddressBytes();
            var yb = y.GetAddressBytes();
            for (int i = 0; i < 4; i++)
            {
                int c = xb[i].CompareTo(yb[i]);
                if (c != 0) return c;
            }
            return 0;
        }

        /// <summary>
        /// Matches saved (trusted) hosts against discovered fingerprints, in saved host order.
        /// When a host's fingerprint was seen on several IPs the numerically smallest IPv4 wins.
        /// </summary>
        public static List<IntranetSyncMatch> MatchHosts(IEnumerable<Host> trustedHosts, IEnumerable<IntranetScanDiscovery> discoveries)
        {
            var matches = new List<IntranetSyncMatch>();
            if (trustedHosts == null) return matches;
            var minIpByFingerprint = new Dictionary<string, string>(StringComparer.Ordinal);
            if (discoveries != null)
            {
                foreach (var d in discoveries)
                {
                    if (d == null) continue;
                    string fp = (d.Fingerprint ?? "").Trim();
                    string ip = (d.Ip ?? "").Trim();
                    if (fp.Length == 0 || ip.Length == 0) continue;
                    string cur;
                    if (!minIpByFingerprint.TryGetValue(fp, out cur) || CompareIPv4(ip, cur) < 0)
                    {
                        minIpByFingerprint[fp] = ip;
                    }
                }
            }
            foreach (var h in trustedHosts)
            {
                if (h == null) continue;
                string fp = (h.HostKeyFingerprint ?? "").Trim();
                if (fp.Length == 0) continue;
                string ip;
                if (!minIpByFingerprint.TryGetValue(fp, out ip)) continue;
                matches.Add(new IntranetSyncMatch { HostId = h.Id ?? "", HostName = h.Name ?? "", Ip = ip });
            }
            return matches;
        }

        /// <summary>Resolves the direct target host for a tunnel on a matched host.</summary>
        public static string ResolveTargetHost(Host host, Tunnel tunnel, string discoveredIp)
        {
            string rhost = tunnel == null ? "" : (tunnel.Rhost ?? "").Trim();
            if (rhost.Length == 0) return discoveredIp;
            if (string.Equals(rhost, "127.0.0.1", StringComparison.OrdinalIgnoreCase)) return discoveredIp;
            if (string.Equals(rhost, "localhost", StringComparison.OrdinalIgnoreCase)) return discoveredIp;
            string addr = host == null ? "" : (host.Addr ?? "").Trim();
            if (addr.Length > 0 && string.Equals(rhost, addr, StringComparison.OrdinalIgnoreCase)) return discoveredIp;
            return rhost;
        }
    }

    /// <summary>Shared display-name rules for tunnels and intranet web services (all platforms).</summary>
    public static class DMDisplayNames
    {
        public static string TunnelDisplayName(Tunnel tunnel)
        {
            if (tunnel == null) return "";
            string name = (tunnel.Name ?? "").Trim();
            if (name.Length > 0) return name;
            if (tunnel.Web != null)
            {
                string title = (tunnel.Web.Title ?? "").Trim();
                if (title.Length > 0) return title;
            }
            return "";
        }

        public static string IntranetDisplayName(IntranetService service, Tunnel sourceTunnel)
        {
            if (service == null) return "";
            string name = (service.Name ?? "").Trim();
            if (name.Length > 0) return name;
            if (sourceTunnel != null)
            {
                string tunnelName = (sourceTunnel.Name ?? "").Trim();
                if (tunnelName.Length > 0) return tunnelName;
            }
            string title = (service.Title ?? "").Trim();
            if (title.Length > 0) return title;
            return (service.Host ?? "") + ":" + service.Port.ToString(CultureInfo.InvariantCulture);
        }

        public static string IntranetDisplayName(IntranetService service, IEnumerable<Tunnel> tunnels)
        {
            Tunnel source = null;
            if (service != null && tunnels != null && !string.IsNullOrEmpty(service.SourceTunnelId))
            {
                foreach (var t in tunnels)
                {
                    if (t != null && t.Id == service.SourceTunnelId) { source = t; break; }
                }
            }
            return IntranetDisplayName(service, source);
        }
    }
}
