using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class IntranetSyncTests
    {
        private const string Fp1 = "SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
        private const string Fp2 = "SHA256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB";
        private const string FpUnknown = "SHA256:CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC";

        public static async Task RunAsync()
        {
            SubnetsAndPorts();
            ScanHelper();
            FingerprintMatching();
            TargetResolution();
            DisplayNames();
            SyncCopy();
            LegacyState();
            await AppCoreSyncAsync();
        }

        // ---------------- subnet derivation / filtering / dedupe / truncation ----------------

        private static void SubnetsAndPorts()
        {
            Program.Section("intranet sync: subnets / ports");
            Program.Check(IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("192.168.1.10")), "IPv4 内网地址可扫描");
            Program.Check(IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("10.0.0.5")), "IPv4 10/8 可扫描");
            Program.Check(IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("172.16.0.5")), "IPv4 172.16/12 可扫描");
            Program.Check(!IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("127.0.0.1")), "127/8 回环被排除");
            Program.Check(!IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("169.254.3.4")), "169.254/16 链路本地被排除");
            Program.Check(!IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("0.1.2.3")), "0/8 被排除");
            Program.Check(!IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("224.0.0.1")), "组播被排除");
            Program.Check(!IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("239.1.2.3")), "组播 239 被排除");
            Program.Check(!IntranetSync.IsScannableIPv4(System.Net.IPAddress.Parse("255.255.255.255")), "广播被排除");

            var derived = IntranetSync.DeriveSubnets(new[]
            {
                "192.168.1.10", "192.168.1.254", "10.0.0.5", "10.0.0.9",
                "127.0.0.1", "169.254.1.5", "0.1.2.3", "224.0.0.1", "239.1.2.3", "255.255.255.255",
                "2.3.4.5", "192.168.2.1", "not-an-ip", ""
            });
            Program.Check(derived.Count == 4, "网段去重后数量 4: " + derived.Count);
            Program.Check(derived.Count == 4 && derived[0] == "10.0.0" && derived[1] == "192.168.1" && derived[2] == "192.168.2" && derived[3] == "2.3.4", "网段按字符串排序: " + string.Join(",", derived.ToArray()));
            Program.Check(derived.Count(x => x == "192.168.1") == 1, "同 /24 多地址去重为一个网段");
            Program.Check(!derived.Contains("127.0.0") && !derived.Contains("169.254") && !derived.Contains("0.1.2") && !derived.Contains("224.0.0") && !derived.Contains("239.1.2"), "被排除地址不产生网段");

            var many = new List<string>();
            for (int i = 0; i < 10; i++) many.Add("10.0." + i + ".5");
            var truncated = IntranetSync.DeriveSubnets(many);
            Program.Check(truncated.Count == 8, "网段最多截断为 8 个");
            Program.Check(truncated.Count == 8 && truncated[0] == "10.0.0" && truncated[7] == "10.0.7" && !truncated.Contains("10.0.8"), "截断保留排序前 8 个");

            var ips = IntranetSync.ExpandIps(new List<string> { "192.168.1" });
            Program.Check(ips.Count == 254, "单个 /24 展开 254 个地址");
            Program.Check(ips[0] == "192.168.1.1" && ips[253] == "192.168.1.254", "展开范围 .1-.254");
            Program.Check(ips.Contains("192.168.1.37") && !ips.Contains("192.168.1.0") && !ips.Contains("192.168.1.255"), "扫描范围包含本机 IP 且排除 .0/.255");

            var hosts = new List<Host>
            {
                new Host { Id = "h0", Name = "no-fp", Port = 22, HostKeyFingerprint = "   " },
                new Host { Id = "h1", Name = "A", Port = 22, HostKeyFingerprint = "  " + Fp1 + "  " },
                new Host { Id = "h2", Name = "B", Port = 2222 },
                new Host { Id = "h3", Name = "C", Port = 2222, HostKeyFingerprint = Fp2 }
            };
            var trusted = IntranetSync.TrustedHosts(hosts);
            Program.Check(trusted.Count == 2 && trusted[0].Id == "h1" && trusted[1].Id == "h3", "信任主机按原顺序过滤 trim 后为空的指纹");
            var ports = IntranetSync.CollectPorts(trusted);
            Program.Check(ports.Count == 2 && ports[0] == 22 && ports[1] == 2222, "SSH 端口固定含 22 并去重");

            var portHosts = new List<Host>();
            portHosts.Add(new Host { Id = "p0", Port = 2222 });
            portHosts.Add(new Host { Id = "p1", Port = 2222 });
            portHosts.Add(new Host { Id = "p2", Port = 0 });
            portHosts.Add(new Host { Id = "p3", Port = 70000 });
            for (int i = 0; i < 16; i++) portHosts.Add(new Host { Id = "q" + i, Port = 2200 + i });
            var capped = IntranetSync.CollectPorts(portHosts);
            Program.Check(capped.Count == 16, "SSH 端口最多取前 16 个: " + capped.Count);
            Program.Check(capped[0] == 22 && capped[1] == 2222 && capped[2] == 2200 && capped[15] == 2213, "SSH 端口 22 优先并保持顺序截断: " + string.Join(",", capped.ConvertAll(x => x.ToString()).ToArray()));
            Program.Check(!capped.Contains(0) && !capped.Contains(70000) && !capped.Contains(2214), "非法端口被忽略，超出 16 个的端口被截断");
        }

        // ---------------- bounded scan helper ----------------

        private static void ScanHelper()
        {
            Program.Section("intranet sync: scan helper");
            double handshake = IntranetSync.HandshakeTimeoutSeconds;
            Program.Check(handshake >= 0.8 && handshake <= 1.2, "握手超时约 1 秒: " + handshake);
            Program.Check(IntranetSync.ScanConcurrency >= 32 && IntranetSync.ScanConcurrency <= 64, "扫描并发在 32-64 之间: " + IntranetSync.ScanConcurrency);

            int total = 0;
            int current = 0;
            int maxConcurrent = 0;
            double seenTimeout = -1;
            var gate = new object();
            var results = IntranetSync.Scan(new List<string> { "192.168.1" }, new List<int> { 22, 2222 },
                delegate(string ip, int port, double timeout)
                {
                    lock (gate)
                    {
                        total++;
                        current++;
                        if (current > maxConcurrent) maxConcurrent = current;
                        seenTimeout = timeout;
                    }
                    try
                    {
                        Thread.Sleep(1);
                        if (ip == "192.168.1.7" && port == 22) return Fp1;
                        if (ip == "192.168.1.9" && port == 2222) return Fp2;
                        return null;
                    }
                    finally
                    {
                        lock (gate) { current--; }
                    }
                }, 4, 1.0);
            Program.Check(total == 254 * 2, "扫描覆盖 254 IP x 2 端口: " + total);
            Program.Check(maxConcurrent >= 1 && maxConcurrent <= 4, "并发有界: " + maxConcurrent);
            Program.Check(seenTimeout == 1.0, "扫描传递约 1 秒超时参数: " + seenTimeout);
            Program.Check(results.Count == 2, "只记录成功的主机密钥指纹");
            Program.Check(results.Any(r => r.Ip == "192.168.1.7" && r.Port == 22 && r.Fingerprint == Fp1), "记录 192.168.1.7:22 指纹");
            Program.Check(results.Any(r => r.Ip == "192.168.1.9" && r.Port == 2222 && r.Fingerprint == Fp2), "记录 192.168.1.9:2222 指纹");

            var throwing = IntranetSync.Scan(new List<string> { "192.168.1" }, new List<int> { 22 },
                delegate(string ip, int port, double timeout) { throw new Exception("boom"); }, 4, 1.0);
            Program.Check(throwing.Count == 0, "扫描中异常被吞掉，不产生发现项");
        }

        // ---------------- fingerprint matching / multiple IPs ----------------

        private static void FingerprintMatching()
        {
            Program.Section("intranet sync: fingerprint matching");
            Program.Check(IntranetSync.CompareIPv4("192.168.1.9", "192.168.1.10") < 0, "IPv4 数值比较 9 < 10");
            Program.Check(IntranetSync.CompareIPv4("10.0.0.7", "10.0.0.8") < 0, "IPv4 数值比较 7 < 8");

            var hosts = new List<Host>
            {
                new Host { Id = "h1", Name = "主机甲", HostKeyFingerprint = Fp1 },
                new Host { Id = "h2", Name = "主机乙", HostKeyFingerprint = "  " + Fp2 + "  " },
                new Host { Id = "h3", Name = "未发现", HostKeyFingerprint = "SHA256:MISSING" },
                new Host { Id = "h4", Name = "无指纹", HostKeyFingerprint = "" },
                new Host { Id = "h5", Name = "同指纹主机", HostKeyFingerprint = Fp1 }
            };
            var discoveries = new List<IntranetScanDiscovery>
            {
                new IntranetScanDiscovery { Ip = "192.168.1.10", Port = 22, Fingerprint = Fp1 },
                new IntranetScanDiscovery { Ip = "192.168.1.100", Port = 22, Fingerprint = Fp1 },
                new IntranetScanDiscovery { Ip = "192.168.1.9", Port = 2222, Fingerprint = Fp1 },
                new IntranetScanDiscovery { Ip = "10.0.0.8", Port = 22, Fingerprint = Fp2 },
                new IntranetScanDiscovery { Ip = "10.0.0.7", Port = 22, Fingerprint = Fp2 },
                new IntranetScanDiscovery { Ip = "192.168.1.1", Port = 22, Fingerprint = FpUnknown }
            };
            var matches = IntranetSync.MatchHosts(IntranetSync.TrustedHosts(hosts), discoveries);
            Program.Check(matches.Count == 3, "按已保存主机顺序匹配 3 台主机: " + matches.Count);
            Program.Check(matches.Count == 3 && matches[0].HostId == "h1" && matches[1].HostId == "h2" && matches[2].HostId == "h5", "匹配顺序与已保存主机顺序一致");
            Program.Check(matches.Count == 3 && matches[0].Ip == "192.168.1.9" && matches[1].Ip == "10.0.0.7" && matches[2].Ip == "192.168.1.9", "同一主机多 IP 取数值最小 IP");
            Program.Check(matches.Count == 3 && matches[0].HostName == "主机甲" && matches[1].HostName == "主机乙", "匹配项含 hostName");
            Program.Check(!matches.Any(m => m.HostId == "h3" || m.HostId == "h4"), "未发现/无指纹主机不出现在匹配项");

            var none = IntranetSync.MatchHosts(IntranetSync.TrustedHosts(hosts), new List<IntranetScanDiscovery>());
            Program.Check(none.Count == 0, "无发现项时无匹配");
        }

        // ---------------- target host resolution ----------------

        private static void TargetResolution()
        {
            Program.Section("intranet sync: target host resolution");
            var h = new Host { Id = "h1", Addr = "192.168.1.50" };
            Program.Check(IntranetSync.ResolveTargetHost(h, new Tunnel { Rhost = "" }, "192.168.1.7") == "192.168.1.7", "rhost 为空 -> 发现 IP");
            Program.Check(IntranetSync.ResolveTargetHost(h, new Tunnel { Rhost = "   " }, "192.168.1.7") == "192.168.1.7", "rhost 空白 -> 发现 IP");
            Program.Check(IntranetSync.ResolveTargetHost(h, new Tunnel { Rhost = " 127.0.0.1 " }, "192.168.1.7") == "192.168.1.7", "rhost 127.0.0.1 -> 发现 IP");
            Program.Check(IntranetSync.ResolveTargetHost(h, new Tunnel { Rhost = "localhost" }, "192.168.1.7") == "192.168.1.7", "rhost localhost -> 发现 IP");
            Program.Check(IntranetSync.ResolveTargetHost(h, new Tunnel { Rhost = "LOCALHOST" }, "192.168.1.7") == "192.168.1.7", "rhost LOCALHOST 不区分大小写 -> 发现 IP");
            Program.Check(IntranetSync.ResolveTargetHost(h, new Tunnel { Rhost = "192.168.1.50" }, "192.168.1.7") == "192.168.1.7", "rhost 等于 H.addr -> 发现 IP");
            Program.Check(IntranetSync.ResolveTargetHost(h, new Tunnel { Rhost = "192.168.1.7" }, "192.168.1.7") == "192.168.1.7", "rhost 已是发现 IP -> 保持不变");

            var hDomain = new Host { Id = "h2", Addr = "MyHost.Local" };
            Program.Check(IntranetSync.ResolveTargetHost(hDomain, new Tunnel { Rhost = "myhost.local" }, "10.0.0.9") == "10.0.0.9", "rhost 与 H.addr 域名不区分大小写相等 -> 发现 IP");
            Program.Check(IntranetSync.ResolveTargetHost(h, new Tunnel { Rhost = "10.9.9.9" }, "192.168.1.7") == "10.9.9.9", "其它 rhost 保留原值");
        }

        // ---------------- display name rules ----------------

        private static void DisplayNames()
        {
            Program.Section("intranet sync: display name rules");
            Program.Check(DMDisplayNames.TunnelDisplayName(new Tunnel { Name = " 博客 ", Web = new WebInfo { Title = "网页标题" } }) == "博客", "隧道展示名优先 trim(name)");
            Program.Check(DMDisplayNames.TunnelDisplayName(new Tunnel { Name = "   ", Web = new WebInfo { Title = " 网页标题 " } }) == "网页标题", "隧道 name 为空时回退 web.title");
            Program.Check(DMDisplayNames.TunnelDisplayName(new Tunnel { Name = "", Web = null }) == "", "隧道无 name/web 时沿用默认显示");

            var sourceWithName = new Tunnel { Id = "t1", Name = " 来源隧道 " };
            var sourceNoName = new Tunnel { Id = "t2", Name = "  ", Web = new WebInfo { Title = "隧道网页" } };
            var tunnels = new List<Tunnel> { sourceWithName, sourceNoName };

            var s1 = new IntranetService { Host = "192.168.1.10", Port = 8080, Title = "网页标题", Name = " 我的服务 ", SourceTunnelId = "t1" };
            Program.Check(DMDisplayNames.IntranetDisplayName(s1, tunnels) == "我的服务", "内网展示名优先 trim(name)");
            var s2 = new IntranetService { Host = "192.168.1.10", Port = 8080, Title = "网页标题", Name = "  ", SourceTunnelId = "t1" };
            Program.Check(DMDisplayNames.IntranetDisplayName(s2, tunnels) == "来源隧道", "name 为空时回退来源隧道 name");
            var s3 = new IntranetService { Host = "192.168.1.10", Port = 8080, Title = " 标题 ", Name = "", SourceTunnelId = "t2" };
            Program.Check(DMDisplayNames.IntranetDisplayName(s3, tunnels) == "标题", "来源隧道 name 为空时回退 title（不取 tunnel.web.title）");
            var s4 = new IntranetService { Host = "192.168.1.10", Port = 8080, Title = "", Name = "", SourceTunnelId = "missing" };
            Program.Check(DMDisplayNames.IntranetDisplayName(s4, tunnels) == "192.168.1.10:8080", "无 name/来源隧道/title 时回退 host:port");
            var s5 = new IntranetService { Host = "192.168.1.10", Port = 8080, Title = " 标题 ", Name = "", SourceTunnelId = "t1" };
            Program.Check(DMDisplayNames.IntranetDisplayName(s5, new Tunnel { Id = "t1", Name = "" }) == "标题", "来源隧道存在但 name 为空 -> title");
        }

        // ---------------- unified sync copy (four-platform parity) ----------------

        private static void SyncCopy()
        {
            // 字面量与 macOS IntranetSync.*Message / Android IntranetSyncLogic.MSG_* /
            // HarmonyOS INTRANET_SYNC_MSG_* 逐字一致；任一端改文案时此断言会失败。
            Program.Section("intranet sync: unified copy");
            Program.Check(IntranetSync.BusyMessage == "内网同步正在进行中，请稍候…", "重入提示文案");
            Program.Check(IntranetSync.NoTrustedHostsMessage == "没有已信任指纹的主机，请先连接一次主机确认指纹", "无信任指纹错误文案");
            Program.Check(IntranetSync.NoSubnetsMessage == "未找到可扫描的内网网段", "无可用网段错误文案");
            Program.Check(IntranetSync.SyncFailedMessage == "同步失败，请重试", "同步失败兜底文案");
        }

        // ---------------- legacy state.json compatibility ----------------

        private static void LegacyState()
        {
            Program.Section("intranet sync: legacy state compatibility");
            var dir = TestUtil.TempDir("intranet-sync-legacy");
            var sshDir = TestUtil.TempDir("intranet-sync-legacy-ssh");
            try
            {
                var statePath = Path.Combine(dir, "state.json");
                File.WriteAllText(statePath,
                    "{\"hosts\":[],\"tunnels\":[],\"keys\":[],\"settings\":{\"intranetEnabled\":true}," +
                    "\"intranet\":[{\"id\":\"i1\",\"host\":\"192.168.1.10\",\"port\":8080,\"scheme\":\"http\",\"title\":\"路由器\"}]}");
                var store = new StateStore(dir);
                var loaded = store.Load();
                Program.Check(loaded != null && loaded.Intranet.Count == 1, "旧 state.json 载入 intranet 条目");
                if (loaded != null && loaded.Intranet.Count == 1)
                {
                    var it = loaded.Intranet[0];
                    Program.Check(it.Name == null || it.Name == "", "旧 state 缺 name 默认空");
                    Program.Check(it.SourceHostId == null || it.SourceHostId == "", "旧 state 缺 sourceHostId 默认空");
                    Program.Check(it.SourceTunnelId == null || it.SourceTunnelId == "", "旧 state 缺 sourceTunnelId 默认空");
                }
                var core = new AppCore(dir, new MemorySecretStore(), sshDir);
                try
                {
                    Program.Check(core.Intranet.Count == 1 && core.Intranet[0].Name == "" && core.Intranet[0].SourceHostId == "" && core.Intranet[0].SourceTunnelId == "", "AppCore 载入旧 state 后新字段为空串");
                }
                finally { try { core.Shutdown(); } catch { } }

                File.WriteAllText(statePath,
                    "{\"intranet\":[{\"id\":\"i2\",\"host\":\"192.168.1.11\",\"port\":8081,\"scheme\":\"https\",\"title\":\"页面\",\"name\":null,\"sourceHostId\":null,\"sourceTunnelId\":null}]}");
                var normalized = new StateStore(dir).Load();
                Program.Check(normalized != null && normalized.Intranet.Count == 1 && normalized.Intranet[0].Name == "" && normalized.Intranet[0].SourceHostId == "" && normalized.Intranet[0].SourceTunnelId == "", "新字段为 null 时归一化为空串");

                var write = new PersistedState
                {
                    Intranet = { new IntranetService { Id = "i3", Host = "192.168.1.12", Port = 8082, Scheme = "http", Title = "标题", Name = "服务名", SourceHostId = "h1", SourceTunnelId = "t1" } }
                };
                new StateStore(dir).Save(write);
                var json = File.ReadAllText(statePath);
                Program.Check(json.Contains("\"name\": \"服务名\""), "intranet name 使用 camelCase JSON 键");
                Program.Check(json.Contains("\"sourceHostId\": \"h1\""), "intranet sourceHostId 使用 camelCase JSON 键");
                Program.Check(json.Contains("\"sourceTunnelId\": \"t1\""), "intranet sourceTunnelId 使用 camelCase JSON 键");
                var round = new StateStore(dir).Load();
                Program.Check(round != null && round.Intranet.Count == 1 && round.Intranet[0].Name == "服务名" && round.Intranet[0].SourceHostId == "h1" && round.Intranet[0].SourceTunnelId == "t1", "新字段持久化往返");
            }
            finally
            {
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }

        // ---------------- AppCore sync end-to-end with injected scanner/probe ----------------

        private static async Task AppCoreSyncAsync()
        {
            Program.Section("appcore intranet sync");
            var dir = TestUtil.TempDir("core-intranet-sync");
            var sshDir = TestUtil.TempDir("core-intranet-sync-ssh");
            var secrets = new MemorySecretStore();
            var core = new AppCore(dir, secrets, sshDir);
            var ev = new EventCollector();
            core.OnEvent += ev.Add;
            var statePath = Path.Combine(dir, "state.json");
            try
            {
                // ---- no trusted fingerprint hosts ----
                var mark = ev.Mark();
                await core.SyncIntranetAsync();
                var noFp = ev.WaitFor<IntranetSyncEvent>(mark, e => e.Done, 3000);
                Program.Check(noFp != null && !noFp.Ok && noFp.Error == "没有已信任指纹的主机，请先连接一次主机确认指纹", "无信任指纹错误文案: " + (noFp == null ? "null" : noFp.Error));
                Program.Check(ev.Since(mark).Any(e => { var se = e as IntranetSyncEvent; return se != null && !se.Done; }), "同步开始发出进行中事件");
                Program.Check(!File.Exists(statePath), "无指纹失败不持久化");

                // ---- trusted host, no scannable subnet ----
                var h1 = new Host { Id = "h1", Name = "主机甲", Addr = "192.168.1.50", Port = 22, HostKeyFingerprint = Fp1 };
                var h2 = new Host { Id = "h2", Name = "主机乙", Addr = "10.0.0.5", Port = 2222, HostKeyFingerprint = "  " + Fp2 + "  " };
                var h3 = new Host { Id = "h3", Name = "未信任", Addr = "10.0.0.6", Port = 22, HostKeyFingerprint = "" };
                core.Hosts.Add(h1);
                core.Hosts.Add(h2);
                core.Hosts.Add(h3);
                core.IntranetSyncAddresses = delegate { return new List<string> { "127.0.0.1", "169.254.1.2" }; };
                mark = ev.Mark();
                await core.SyncIntranetAsync();
                var noSubnet = ev.WaitFor<IntranetSyncEvent>(mark, e => e.Done, 3000);
                Program.Check(noSubnet != null && !noSubnet.Ok && noSubnet.Error == "未找到可扫描的内网网段", "无可用网段错误文案: " + (noSubnet == null ? "null" : noSubnet.Error));

                // ---- no match ----
                core.IntranetSyncAddresses = delegate { return new List<string> { "192.168.1.50" }; };
                var discovered = new List<IntranetScanDiscovery>
                {
                    new IntranetScanDiscovery { Ip = "192.168.1.10", Port = 22, Fingerprint = Fp1 },
                    new IntranetScanDiscovery { Ip = "192.168.1.7", Port = 22, Fingerprint = Fp1 },
                    new IntranetScanDiscovery { Ip = "10.0.0.8", Port = 2222, Fingerprint = Fp2 },
                    new IntranetScanDiscovery { Ip = "10.0.0.9", Port = 2222, Fingerprint = Fp2 },
                    new IntranetScanDiscovery { Ip = "192.168.1.1", Port = 22, Fingerprint = FpUnknown }
                };
                int probeCalls = 0;
                core.IntranetSyncScanner = delegate(List<string> subnets, List<int> ports)
                {
                    return new List<IntranetScanDiscovery> { new IntranetScanDiscovery { Ip = "192.168.1.1", Port = 22, Fingerprint = FpUnknown } };
                };
                core.IntranetSyncProbe = delegate(string host, int port)
                {
                    probeCalls++;
                    return Task.FromResult(new IntranetProbeResult { Ok = false });
                };
                mark = ev.Mark();
                await core.SyncIntranetAsync();
                var noMatch = ev.WaitFor<IntranetSyncEvent>(mark, e => e.Done, 3000);
                Program.Check(noMatch != null && noMatch.Ok && noMatch.Matched == 0 && noMatch.Added == 0 && noMatch.Updated == 0, "无匹配时 Ok 且计数为 0");
                Program.Check(noMatch != null && noMatch.Matches != null && noMatch.Matches.Count == 0, "无匹配时 matches 为空");
                Program.Check(noMatch != null && noMatch.Discovered == 0, "无匹配时 discovered=0");
                Program.Check(probeCalls == 0, "无匹配时不执行直连探测");
                Program.Check(!ev.Since(mark).Any(e => e is StateEvent), "无变更时不刷新状态");

                // ---- full upsert round ----
                var t1 = new Tunnel { Id = "t1", HostId = "h1", Name = "主站", Rhost = "", Rp = 8080, Lp = 18080 };
                var t2 = new Tunnel { Id = "t2", HostId = "h1", Rhost = "custom.host", Rp = 8081, Lp = 18081 };
                var t3 = new Tunnel { Id = "t3", HostId = "h1", Rhost = "Other.Host", Rp = 8090, Lp = 18082 };
                var t4 = new Tunnel { Id = "t4", HostId = "h1", Rhost = "192.168.1.50", Rp = 8091, Lp = 18083 };
                var t5 = new Tunnel { Id = "t5", HostId = "h1", Rhost = "LOCALHOST", Rp = 8080, Lp = 18084 };
                var t6 = new Tunnel { Id = "t6", HostId = "h2", Rhost = "", Rp = 9000, Lp = 18085, Web = new WebInfo { Title = "乙网页", Scheme = "http", Status = 200 } };
                var t7 = new Tunnel { Id = "t7", HostId = "h1", Rhost = "", Rp = 8092, Lp = 18086 };
                var t8 = new Tunnel { Id = "t8", HostId = "h3", Rhost = "", Rp = 7777, Lp = 18087 };
                core.Tunnels.Add(t1); core.Tunnels.Add(t2); core.Tunnels.Add(t3); core.Tunnels.Add(t4);
                core.Tunnels.Add(t5); core.Tunnels.Add(t6); core.Tunnels.Add(t7); core.Tunnels.Add(t8);

                var existing1 = new IntranetService { Id = "i1", Host = "old.host", Port = 1, Scheme = "http", Title = "旧标题", Name = "我的服务", SourceHostId = "old", SourceTunnelId = "t1" };
                var existing2 = new IntranetService { Id = "i2", Host = "custom.host", Port = 8081, Scheme = "http", Title = "旧页", Name = "已有名" };
                var existing3 = new IntranetService { Id = "i3", Host = "10.9.9.9", Port = 1234, Scheme = "http", Title = "保留", Name = "未扫到" };
                core.Intranet.Add(existing1); core.Intranet.Add(existing2); core.Intranet.Add(existing3);

                List<string> seenSubnets = null;
                List<int> seenPorts = null;
                var probeKeys = new List<string>();
                core.IntranetSyncScanner = delegate(List<string> subnets, List<int> ports)
                {
                    seenSubnets = new List<string>(subnets);
                    seenPorts = new List<int>(ports);
                    return new List<IntranetScanDiscovery>(discovered);
                };
                core.IntranetSyncProbe = delegate(string host, int port)
                {
                    string k = (host + ":" + port).ToLowerInvariant();
                    probeKeys.Add(k);
                    IntranetProbeResult r;
                    if (k == "192.168.1.7:8080") r = new IntranetProbeResult { Ok = true, Scheme = "http", Title = "新标题" };
                    else if (k == "custom.host:8081") r = new IntranetProbeResult { Ok = true, Scheme = "https", Title = "更新页" };
                    else if (k == "other.host:8090") r = new IntranetProbeResult { Ok = false, Error = "不是网页" };
                    else if (k == "192.168.1.7:8091") r = new IntranetProbeResult { Ok = true, Scheme = "http", Title = "新增8091" };
                    else if (k == "10.0.0.8:9000") r = new IntranetProbeResult { Ok = true, Scheme = "https", Title = "" };
                    else if (k == "192.168.1.7:8092") r = new IntranetProbeResult { Ok = true, Scheme = "http", Title = "" };
                    else r = new IntranetProbeResult { Ok = false, Error = "unexpected " + k };
                    return Task.FromResult(r);
                };

                mark = ev.Mark();
                await core.SyncIntranetAsync();
                var done = ev.WaitFor<IntranetSyncEvent>(mark, e => e.Done, 8000);
                Program.Check(done != null && done.Ok, "同步完成事件 Ok");
                Program.Check(done != null && done.Matched == 2 && done.Added == 3 && done.Updated == 2, "同步摘要 matched=2 added=3 updated=2: " + (done == null ? "null" : (done.Matched + "/" + done.Added + "/" + done.Updated)));
                Program.Check(done != null && done.Discovered == 5, "discovered = 成功直连探测的服务数: " + (done == null ? "null" : done.Discovered.ToString()));
                Program.Check(done != null && done.Matches != null && done.Matches.Count == 2 && done.Matches[0].HostId == "h1" && done.Matches[0].Ip == "192.168.1.7" && done.Matches[0].HostName == "主机甲" && done.Matches[1].HostId == "h2" && done.Matches[1].Ip == "10.0.0.8", "匹配设备行含 hostName 与最小 IP");
                Program.Check(done != null && done.Matches != null && done.Matches.Count == 2 && done.Matches[0].Names != null && done.Matches[0].Names.SequenceEqual(new[] { "我的服务", "已有名", "新增8091", "192.168.1.7:8092" }), "匹配主机附带服务展示名（macOS servicesByHost 等价物）: " + (done == null || done.Matches == null || done.Matches.Count == 0 ? "null" : string.Join(",", done.Matches[0].Names.ToArray())));
                Program.Check(done != null && done.Matches != null && done.Matches.Count == 2 && done.Matches[1].Names != null && done.Matches[1].Names.SequenceEqual(new[] { "乙网页" }), "主机乙附带服务展示名: " + (done == null || done.Matches == null || done.Matches.Count < 2 ? "null" : string.Join(",", done.Matches[1].Names.ToArray())));
                Program.Check(seenSubnets != null && seenSubnets.Count == 1 && seenSubnets[0] == "192.168.1", "扫描网段来自本机地址推导");
                Program.Check(seenPorts != null && seenPorts.Count == 2 && seenPorts[0] == 22 && seenPorts[1] == 2222, "扫描端口来自信任主机去重");
                Program.Check(probeKeys.Count == 6 && probeKeys.Count(k => k == "192.168.1.7:8080") == 1, "本轮按 targetHost:port 去重（重复跳过探测）: " + string.Join(",", probeKeys.ToArray()));
                Program.Check(probeKeys.Contains("custom.host:8081") && probeKeys.Contains("other.host:8090") && probeKeys.Contains("192.168.1.7:8091") && probeKeys.Contains("10.0.0.8:9000"), "非本地 rhost 直接探测该地址，rhost 为 H.addr/localhost 时用发现 IP");
                Program.Check(ev.Since(mark).Any(e => e is StateEvent), "有新增/更新时刷新状态事件");
                Program.Check(File.Exists(statePath), "有新增/更新时持久化 state.json");

                Program.Check(existing1.Host == "192.168.1.7" && existing1.Port == 8080 && existing1.Scheme == "http" && existing1.Title == "新标题" && existing1.SourceHostId == "h1" && existing1.SourceTunnelId == "t1", "已有 sourceTunnelId 条目原地更新");
                Program.Check(existing1.Name == "我的服务", "原地更新不改 name");
                Program.Check(existing2.SourceHostId == "h1" && existing2.SourceTunnelId == "t2" && existing2.Scheme == "https" && existing2.Title == "更新页" && existing2.Host == "custom.host", "已有 host:port 条目被采纳并写入来源");
                Program.Check(existing2.Name == "已有名", "采纳已有条目不修改 name");
                Program.Check(existing3.Host == "10.9.9.9" && existing3.Port == 1234 && existing3.Title == "保留" && existing3.Name == "未扫到" && existing3.SourceHostId == "" && existing3.SourceTunnelId == "", "未扫到的条目保留不动");
                Program.Check(core.Intranet.Count == 6, "新增 3 个条目后总数 6: " + core.Intranet.Count);

                var n4 = core.Intranet.FirstOrDefault(x => x.SourceTunnelId == "t4");
                Program.Check(n4 != null && n4.Host == "192.168.1.7" && n4.Port == 8091 && n4.Scheme == "http" && n4.Title == "新增8091" && n4.Name == "" && n4.SourceHostId == "h1", "新增条目字段正确 (t4)");
                var n6 = core.Intranet.FirstOrDefault(x => x.SourceTunnelId == "t6");
                Program.Check(n6 != null && n6.Host == "10.0.0.8" && n6.Port == 9000 && n6.Scheme == "https" && n6.Title == "乙网页" && n6.Name == "" && n6.SourceHostId == "h2", "探测标题为空时回退隧道 web.title (t6)");
                var n7 = core.Intranet.FirstOrDefault(x => x.SourceTunnelId == "t7");
                Program.Check(n7 != null && n7.Title == "" && n7.Name == "" && n7.Port == 8092, "探测标题与 web 均为空时 title 存空串 (t7)");
                Program.Check(!core.Intranet.Any(x => x.SourceTunnelId == "t3"), "探测失败跳过该隧道不创建条目 (t3)");
                Program.Check(!core.Intranet.Any(x => x.SourceTunnelId == "t5"), "同轮重复目标跳过不创建条目 (t5)");
                Program.Check(!core.Intranet.Any(x => x.SourceTunnelId == "t8"), "未匹配主机的隧道不处理 (t8)");
                Program.Check(core.Intranet.Count(x => x.SourceTunnelId == "t1") == 1 && core.Intranet.Count(x => x.Host == "192.168.1.7" && x.Port == 8080) == 1, "原地更新不产生重复条目");

                var json = File.ReadAllText(statePath);
                Program.Check(json.Contains("\"sourceHostId\"") && json.Contains("\"sourceTunnelId\"") && json.Contains("\"name\""), "state.json 含 camelCase 新字段");
                Program.Check(!json.Contains("\"password\":") && !json.Contains("PRIVATE KEY"), "state.json 不含凭据");
                Program.Check(core.Hosts.Count == 3 && core.Tunnels.Count == 8, "同步不修改 hosts/tunnels 数量");
                Program.Check(core.Hosts[0].HostKeyFingerprint == Fp1 && core.Hosts[1].HostKeyFingerprint == "  " + Fp2 + "  ", "同步不修改主机指纹/信任状态");
                Program.Check(core.Tunnels[0].Rhost == "" && core.Tunnels[1].Rhost == "custom.host" && core.Tunnels[1].Rp == 8081, "同步不修改隧道配置");

                // ---- second run: idempotent, no changes -> no persist / no state emit ----
                mark = ev.Mark();
                await core.SyncIntranetAsync();
                var again = ev.WaitFor<IntranetSyncEvent>(mark, e => e.Done, 8000);
                Program.Check(again != null && again.Ok && again.Matched == 2 && again.Added == 0 && again.Updated == 0, "第二次同步无变化: " + (again == null ? "null" : (again.Added + "/" + again.Updated)));
                Program.Check(!ev.Since(mark).Any(e => e is StateEvent), "无变化时不刷新状态/不持久化");
                Program.Check(core.Intranet.Count == 6, "第二次同步后条目数不变");

                // ---- adoption matches host case-insensitively ----
                core.Tunnels.Add(new Tunnel { Id = "t9", HostId = "h1", Rhost = "Case.Target", Rp = 8095, Lp = 18095 });
                var existing4 = new IntranetService { Id = "i4", Host = "case.target", Port = 8095, Scheme = "http", Title = "旧页", Name = "大小写已有" };
                core.Intranet.Add(existing4);
                core.IntranetSyncProbe = delegate(string host, int port)
                {
                    string k = (host + ":" + port).ToLowerInvariant();
                    if (k == "case.target:8095") return Task.FromResult(new IntranetProbeResult { Ok = true, Scheme = "https", Title = "大小写更新" });
                    if (k == "192.168.1.7:8080") return Task.FromResult(new IntranetProbeResult { Ok = true, Scheme = "http", Title = "新标题" });
                    if (k == "custom.host:8081") return Task.FromResult(new IntranetProbeResult { Ok = true, Scheme = "https", Title = "更新页" });
                    if (k == "192.168.1.7:8091") return Task.FromResult(new IntranetProbeResult { Ok = true, Scheme = "http", Title = "新增8091" });
                    if (k == "10.0.0.8:9000") return Task.FromResult(new IntranetProbeResult { Ok = true, Scheme = "https", Title = "" });
                    if (k == "192.168.1.7:8092") return Task.FromResult(new IntranetProbeResult { Ok = true, Scheme = "http", Title = "" });
                    return Task.FromResult(new IntranetProbeResult { Ok = false });
                };
                mark = ev.Mark();
                await core.SyncIntranetAsync();
                var caseRun = ev.WaitFor<IntranetSyncEvent>(mark, e => e.Done, 8000);
                Program.Check(caseRun != null && caseRun.Ok && caseRun.Matched == 2 && caseRun.Added == 0 && caseRun.Updated == 1, "host 不区分大小写采纳已有条目: " + (caseRun == null ? "null" : (caseRun.Added + "/" + caseRun.Updated)));
                Program.Check(existing4.SourceHostId == "h1" && existing4.SourceTunnelId == "t9" && existing4.Scheme == "https" && existing4.Title == "大小写更新" && existing4.Host == "case.target", "大小写不同的已有 host:port 条目被采纳");
                Program.Check(existing4.Name == "大小写已有", "采纳大小写条目不改 name");

                // ---- re-entrancy guard while scanning ----
                var gate = new ManualResetEventSlim(false);
                int scanCalls = 0;
                core.IntranetSyncScanner = delegate(List<string> subnets, List<int> ports)
                {
                    Interlocked.Increment(ref scanCalls);
                    gate.Wait(5000);
                    return new List<IntranetScanDiscovery>();
                };
                var first = core.SyncIntranetAsync();
                Program.Check(TestUtil.WaitUntil(() => Volatile.Read(ref scanCalls) == 1, 3000), "第一次同步进入扫描");
                Program.Check(IntranetSync.BusyMessage == "内网同步正在进行中，请稍候…", "同步进行中文案");
                mark = ev.Mark();
                var second = core.SyncIntranetAsync();
                Program.Check(TestUtil.WaitUntil(() => second.IsCompleted, 1500), "同步进行中再次触发立即返回");
                var busyEv = ev.WaitFor<IntranetSyncEvent>(mark, e => e.Done && !e.Ok, 1500);
                Program.Check(busyEv != null && busyEv.Error == IntranetSync.BusyMessage,
                    "同步进行中再次触发 -> 立即回 busy 错误事件（前端不会停在 running 态）: " + (busyEv == null ? "null" : busyEv.Error));
                gate.Set();
                await Task.WhenAny(first, Task.Delay(5000));
                Program.Check(Volatile.Read(ref scanCalls) == 1, "同步进行中再次触发不会启动第二次扫描: " + scanCalls);
                Program.Check(first.IsCompleted, "第一次同步正常结束");

                // ---- AddIntranetAsync with service name ----
                using (var srv = new OneShotServer("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n<html><head><title>Detected</title></head></html>"))
                {
                    mark = ev.Mark();
                    await core.AddIntranetAsync("127.0.0.1", srv.Port, "  我的门户  ");
                    var addedEv = ev.WaitFor<IntranetAddedEvent>(mark, e => e.Ok, 10000);
                    Program.Check(addedEv != null, "AddIntranetAsync(name) 成功事件");
                    var addedItem = addedEv == null ? null : core.Intranet.FirstOrDefault(x => x.Id == addedEv.Id);
                    Program.Check(addedItem != null && addedItem.Name == "我的门户", "服务名 trim 后保存: " + (addedItem == null ? "null" : "'" + addedItem.Name + "'"));
                    Program.Check(addedItem != null && addedItem.Title == "Detected", "title 仍保存探测到的网页标题: " + (addedItem == null ? "null" : addedItem.Title));
                    Program.Check(addedItem != null && addedItem.Name != addedItem.Title, "网页标题不会写入 name");
                    Program.Check(addedItem != null && addedItem.SourceHostId == "" && addedItem.SourceTunnelId == "", "手动添加条目来源为空");
                }
                using (var srv2 = new OneShotServer("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n<html><head><title>Blank</title></head></html>"))
                {
                    mark = ev.Mark();
                    await core.AddIntranetAsync("127.0.0.1", srv2.Port, "   ");
                    var addedEv2 = ev.WaitFor<IntranetAddedEvent>(mark, e => e.Ok, 10000);
                    var addedItem2 = addedEv2 == null ? null : core.Intranet.FirstOrDefault(x => x.Id == addedEv2.Id);
                    Program.Check(addedItem2 != null && addedItem2.Name == "", "空白服务名保存为空串");
                    Program.Check(addedItem2 != null && addedItem2.Title == "Blank", "服务名留空时 title 仍为探测标题");
                }
            }
            finally
            {
                try { core.Shutdown(); } catch { }
                TestUtil.DeleteDir(dir);
                TestUtil.DeleteDir(sshDir);
            }
        }
    }
}
