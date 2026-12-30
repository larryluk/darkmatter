import com.darkmatter.app.model.Host;
import com.darkmatter.app.model.IntranetService;
import com.darkmatter.app.model.Tunnel;
import com.darkmatter.app.model.WebInfo;
import com.darkmatter.app.store.IntranetSyncLogic;
import com.darkmatter.app.store.IntranetSyncState;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** IntranetSyncLogic 纯逻辑 JVM 校验（展示名 / 网段 / 端口 / 匹配 / 目标规划 / upsert / 搜索 / 指纹）。 */
public class IntranetSyncLogicTest {
    static int passed = 0;
    static int failed = 0;

    static void eq(String label, Object expected, Object actual) {
        boolean ok = expected == null ? actual == null : expected.equals(actual);
        if (ok) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL " + label + ": expected=[" + expected + "] actual=[" + actual + "]");
        }
    }

    static void ok(String label, boolean cond) {
        if (cond) passed++; else { failed++; System.out.println("FAIL " + label); }
    }

    static Host host(String id, String name, String addr, int port, String hostKey) {
        return new Host(id, name, addr, port, "root", "password", "", "", false, hostKey);
    }

    static WebInfo web(String title) {
        return new WebInfo(title, "http", 200);
    }

    static Tunnel tunnel(String id, String hostId, int rp, int lp, String rhost, WebInfo web, String name) {
        return new Tunnel(id, hostId, rp, lp, rhost, false, "up", "done", web, 10, 0, 0,
                true, false, 0, 0, 0, false, name);
    }

    static IntranetService service(String id, String host, int port, String scheme, String title,
                                   String name, String sourceHostId, String sourceTunnelId) {
        return new IntranetService(id, host, port, scheme, title, name, sourceHostId, sourceTunnelId);
    }

    public static void main(String[] args) throws Exception {
        IntranetSyncLogic L = IntranetSyncLogic.INSTANCE;

        // ---------------- 展示名
        Tunnel named = tunnel("t1", "h1", 8080, 18080, "", null, " 隧道名 ");
        Tunnel webTunnel = tunnel("t2", "h1", 80, 18081, "", web(" 网页标题 "), "");
        Tunnel plain = tunnel("t3", "h1", 80, 18082, "", null, "");
        eq("内网 name 优先", "我的路由", L.intranetDisplayName(
                service("i1", "192.168.1.10", 80, "http", "网页标题", " 我的路由 ", "", ""), named));
        eq("内网 来源隧道名", "隧道名", L.intranetDisplayName(
                service("i2", "192.168.1.10", 80, "http", "网页标题", "", "h1", "t1"), named));
        eq("内网 title 回退", "网页标题", L.intranetDisplayName(
                service("i3", "192.168.1.10", 80, "http", "网页标题", "", "h1", "missing"), (Tunnel) null));
        eq("内网 host:port 回退", "192.168.1.10:80", L.intranetDisplayName(
                service("i4", "192.168.1.10", 80, "http", "", "", "", ""), (Tunnel) null));
        eq("内网 列表查找来源隧道", "隧道名", L.intranetDisplayName(
                service("i5", "192.168.1.10", 80, "http", "网页标题", "", "h1", "t1"),
                Arrays.asList(plain, named)));
        eq("隧道 name 优先", "隧道名", L.tunnelDisplayName(named, ""));
        eq("隧道 web.title 回退", "网页标题", L.tunnelDisplayName(webTunnel, ""));
        eq("隧道 fallback", "127.0.0.1:18082", L.tunnelDisplayName(plain, "127.0.0.1:18082"));
        eq("隧道 无 fallback", "", L.tunnelDisplayName(plain, ""));

        // ---------------- 网段推导
        List<String> subnets = L.subnetsFromIps(Arrays.asList(
                "192.168.1.23", "192.168.1.45", "10.0.0.5", "127.0.0.1", "169.254.3.4",
                "0.1.2.3", "224.0.0.1", "255.255.255.255", "172.16.5.9"));
        eq("网段 排除+去重+排序", Arrays.asList("10.0.0", "172.16.5", "192.168.1"), subnets);
        eq("网段 本机 IP 前缀", "192.168.31", L.subnetOf("192.168.31.77"));
        eq("网段 排除 127/8", null, L.subnetOf("127.0.0.5"));
        eq("网段 排除 169.254/16", null, L.subnetOf("169.254.1.1"));
        eq("网段 排除 0/8", null, L.subnetOf("0.5.6.7"));
        eq("网段 排除 组播", null, L.subnetOf("239.1.2.3"));
        eq("网段 排除 广播", null, L.subnetOf("255.255.255.255"));
        List<String> many = new ArrayList<>();
        for (int i = 1; i <= 12; i++) many.add("192.168.1" + (i < 10 ? "0" : "") + i + ".9");
        List<String> cap = L.subnetsFromIps(many);
        eq("网段 最多 8 个", 8, cap.size());
        List<String> expectedSorted = new ArrayList<>(many);
        List<String> prefixes = new ArrayList<>();
        for (String ip : expectedSorted) prefixes.add(L.subnetOf(ip));
        Collections.sort(prefixes);
        eq("网段 排序取前 8", prefixes.subList(0, 8), cap);
        eq("网段 扫描范围 1..254", 254, L.ipsInSubnet("192.168.1").size());
        eq("网段 扫描范围含本机 IP", "192.168.1.77", L.ipsInSubnet("192.168.1").get(76));
        eq("网段 扫描范围首尾", "192.168.1.1/192.168.1.254",
                L.ipsInSubnet("192.168.1").get(0) + "/" + L.ipsInSubnet("192.168.1").get(253));

        // ---------------- SSH 端口集合
        List<Host> portHosts = Arrays.asList(
                host("h1", "a", "192.168.1.10", 22, "SHA256:A"),
                host("h2", "b", "192.168.1.20", 2222, "SHA256:B"),
                host("h3", "c", "192.168.1.30", 22, "  "),
                host("h4", "d", "192.168.1.40", 70000, "SHA256:D"),
                host("h5", "e", "192.168.1.50", 22, "SHA256:E"),
                host("h6", "f", "192.168.1.60", 0, "SHA256:F"),
                host("h7", "g", "192.168.1.70", 2200, "SHA256:G"));
        eq("SSH 端口 固定含 22+去重+有效+仅信任主机", Arrays.asList(22, 2222, 2200), L.sshPorts(portHosts));
        eq("SSH 端口 无 22 主机也包含 22", Arrays.asList(22, 2222, 2200),
                L.sshPorts(Arrays.asList(host("p1", "a", "10.1.0.1", 2222, "F1"), host("p2", "b", "10.1.0.2", 2200, "F2"))));
        List<Host> lots = new ArrayList<>();
        for (int i = 0; i < 20; i++) lots.add(host("x" + i, "x", "10.0.0." + (i + 1), i + 1, "SHA256:" + i));
        eq("SSH 端口 最多 16 个", 16, L.sshPorts(lots).size());
        eq("SSH 端口 22 优先", 22, L.sshPorts(lots).get(0));
        eq("SSH 端口 只取前 16 (22+15 个主机端口)", 15, L.sshPorts(lots).get(15));

        // ---------------- 指纹匹配
        Map<String, List<String>> discovered = new HashMap<>();
        discovered.put("SHA256:FP1", Arrays.asList("192.168.1.10", "192.168.1.2", "192.168.1.100"));
        discovered.put("SHA256:FP2", Arrays.asList("10.0.0.10", "10.0.0.9"));
        List<Host> matchHosts = Arrays.asList(
                host("h1", "主机一", "192.168.1.10", 22, "SHA256:FP1"),
                host("h3", "未信任", "192.168.1.30", 22, ""),
                host("h2", "主机二", "192.168.1.20", 2222, "SHA256:FP2"),
                host("h4", "未发现", "192.168.1.40", 22, "SHA256:NOPE"));
        List<IntranetSyncLogic.MatchedHost> matched = L.matchHosts(matchHosts, discovered);
        eq("匹配 主机数量", 2, matched.size());
        eq("匹配 顺序+最小 IP h1", "h1|主机一|192.168.1.2", matched.get(0).getHostId() + "|" + matched.get(0).getHostName() + "|" + matched.get(0).getIp());
        eq("匹配 数值最小 IP h2", "10.0.0.9", matched.get(1).getIp());

        // ---------------- 目标地址与去重
        Host h1 = host("h1", "主机一", "192.168.1.10", 22, "SHA256:FP1");
        Host h2 = host("h2", "主机二", "HostB.LAN", 22, "SHA256:FP2");
        eq("targetHost 空 rhost", "10.0.0.5", L.targetHostFor(tunnel("a", "h1", 1, 2, "", null, ""), h1, "10.0.0.5"));
        eq("targetHost 127.0.0.1", "10.0.0.5", L.targetHostFor(tunnel("a", "h1", 1, 2, "127.0.0.1", null, ""), h1, "10.0.0.5"));
        eq("targetHost localhost 忽略大小写", "10.0.0.5", L.targetHostFor(tunnel("a", "h1", 1, 2, " LocalHost ", null, ""), h1, "10.0.0.5"));
        eq("targetHost 等于 H.addr 忽略大小写", "10.0.0.6", L.targetHostFor(tunnel("a", "h2", 1, 2, "hostb.lan", null, ""), h2, "10.0.0.6"));
        eq("targetHost 自定义 rhost", "192.168.1.77", L.targetHostFor(tunnel("a", "h1", 1, 2, "192.168.1.77", null, ""), h1, "10.0.0.5"));

        List<IntranetSyncLogic.MatchedHost> matched2 = Arrays.asList(
                new IntranetSyncLogic.MatchedHost("h1", "主机一", "10.0.0.5"),
                new IntranetSyncLogic.MatchedHost("h2", "主机二", "10.0.0.6"));
        List<Tunnel> allTunnels = Arrays.asList(
                tunnel("tA", "h1", 8080, 1, "", null, ""),
                tunnel("tB", "h1", 8080, 2, "127.0.0.1", null, ""),
                tunnel("tC", "h1", 9090, 3, "LOCALHOST", null, ""),
                tunnel("tD", "h2", 8080, 4, "", null, ""),
                tunnel("tE", "h2", 8080, 5, "10.0.0.6", null, ""),
                tunnel("tF", "h2", 7070, 6, "Other.LAN", null, ""),
                tunnel("tG", "h2", 7070, 7, "other.lan", null, ""));
        List<IntranetSyncLogic.SyncTarget> targets = L.buildTargets(matched2, Arrays.asList(h1, h2), allTunnels);
        List<String> targetKeys = new ArrayList<>();
        for (IntranetSyncLogic.SyncTarget t : targets) targetKeys.add(t.getTunnel().getId() + "=" + t.getTargetHost() + ":" + t.getTargetPort());
        eq("目标 去重+顺序", Arrays.asList(
                "tA=10.0.0.5:8080", "tC=10.0.0.5:9090", "tD=10.0.0.6:8080", "tF=Other.LAN:7070"), targetKeys);

        // ---------------- upsert
        List<IntranetService> list = new ArrayList<>();
        final int[] idSeq = new int[]{0};
        kotlin.jvm.functions.Function0<String> ids = new kotlin.jvm.functions.Function0<String>() {
            @Override public String invoke() { idSeq[0]++; return "new" + idSeq[0]; }
        };
        WebInfo fallbackWeb = web("回退标题");
        Tunnel upsertTunnel = tunnel("t1", "h1", 8080, 18080, "", fallbackWeb, "");
        IntranetSyncLogic.SyncTarget target = new IntranetSyncLogic.SyncTarget(h1, upsertTunnel, "10.0.0.5", "10.0.0.5", 8080);
        eq("upsert 新增", IntranetSyncLogic.UpsertKind.ADDED, L.applyProbe(list, target, "http", "探测标题", ids));
        eq("upsert 新增 数量", 1, list.size());
        IntranetService added = list.get(0);
        eq("upsert 新增 字段", "new1|10.0.0.5|8080|http|探测标题||h1|t1",
                added.getId() + "|" + added.getHost() + "|" + added.getPort() + "|" + added.getScheme() + "|" +
                        added.getTitle() + "|" + added.getName() + "|" + added.getSourceHostId() + "|" + added.getSourceTunnelId());
        eq("upsert 无变化", IntranetSyncLogic.UpsertKind.UNCHANGED, L.applyProbe(list, target, "http", "探测标题", ids));
        eq("upsert 无变化 不新增", 1, list.size());

        // 永不修改已有 name
        list.set(0, added.copy(added.getId(), added.getHost(), added.getPort(), added.getScheme(), added.getTitle(),
                "用户名字", added.getSourceHostId(), added.getSourceTunnelId()));
        IntranetSyncLogic.SyncTarget moved = new IntranetSyncLogic.SyncTarget(h1, upsertTunnel, "10.0.0.5", "10.0.0.9", 8081);
        eq("upsert 原地更新", IntranetSyncLogic.UpsertKind.UPDATED, L.applyProbe(list, moved, "https", "", ids));
        IntranetService updated = list.get(0);
        eq("upsert 原地更新 字段保留 name", "user|new1|10.0.0.9|8081|https|回退标题|用户名字",
                "user|" + updated.getId() + "|" + updated.getHost() + "|" + updated.getPort() + "|" +
                        updated.getScheme() + "|" + updated.getTitle() + "|" + updated.getName());
        eq("upsert 更新后无变化", IntranetSyncLogic.UpsertKind.UNCHANGED, L.applyProbe(list, moved, "https", "", ids));
        eq("upsert 更新不新增", 1, list.size());

        // 采纳同地址同端口条目，name 不动
        List<IntranetService> adoptList = new ArrayList<>();
        adoptList.add(service("i9", "10.0.0.7", 80, "http", "旧标题", "我的名字", "", ""));
        SyncAndAssert(L, adoptList, h2, tunnel("t2", "h2", 80, 18081, "", null, "隧道二"),
                "10.0.0.7", "10.0.0.7", 80, "https", "新标题", ids);
        IntranetService adopted = adoptList.get(0);
        eq("upsert 采纳 字段", "i9|10.0.0.7|80|https|新标题|我的名字|h2|t2|1",
                adopted.getId() + "|" + adopted.getHost() + "|" + adopted.getPort() + "|" + adopted.getScheme() + "|" +
                        adopted.getTitle() + "|" + adopted.getName() + "|" + adopted.getSourceHostId() + "|" +
                        adopted.getSourceTunnelId() + "|" + adoptList.size());
        eq("upsert 采纳 无变化", IntranetSyncLogic.UpsertKind.UNCHANGED, L.applyProbe(
                adoptList, new IntranetSyncLogic.SyncTarget(h2, tunnel("t2", "h2", 80, 18081, "", null, "隧道二"),
                        "10.0.0.7", "10.0.0.7", 80), "https", "新标题", ids));

        // 采纳 host 忽略大小写
        List<IntranetService> caseList = new ArrayList<>();
        caseList.add(service("i10", "Server.LAN", 80, "http", "旧", "名字", "", ""));
        eq("upsert 采纳 host 忽略大小写", IntranetSyncLogic.UpsertKind.UPDATED, L.applyProbe(
                caseList, new IntranetSyncLogic.SyncTarget(h2, tunnel("t3", "h2", 80, 5, "", null, ""),
                        "10.0.0.7", "server.lan", 80), "https", "新", ids));
        eq("upsert 采纳保留原 host", "Server.LAN|i10|1", caseList.get(0).getHost() + "|" + caseList.get(0).getId() + "|" + caseList.size());

        // ---------------- 同步横幅文案（与 macOS / Windows 对齐）
        eq("横幅 无匹配", "未发现与已保存主机指纹一致的内网设备", L.syncBannerText(0, 0, 0, 0));
        eq("横幅 仅新增", "发现 1 个网页服务（新增 1）", L.syncBannerText(2, 1, 0, 1));
        eq("横幅 仅更新", "发现 1 个网页服务（更新 1）", L.syncBannerText(1, 0, 1, 0));
        eq("横幅 新增+更新", "发现 3 个网页服务（新增 1 · 更新 2）", L.syncBannerText(1, 1, 2, 3));
        eq("横幅 均已在列表中", "发现 2 个网页服务，均已在列表中", L.syncBannerText(1, 0, 0, 2));
        eq("横幅 有匹配无可访问服务", "已匹配 1 台主机，未发现可访问的网页服务", L.syncBannerText(1, 0, 0, 0));
        IntranetSyncLogic.MatchedHost mh = new IntranetSyncLogic.MatchedHost("h1", "主机一", "10.0.0.9");
        eq("横幅状态 扫描中", IntranetSyncLogic.MSG_SCANNING_BANNER,
                L.syncBannerFor(new IntranetSyncState(true, false, "", Collections.<IntranetSyncLogic.MatchedHost>emptyList(), 0, 0, 0)));
        eq("横幅状态 失败", IntranetSyncLogic.MSG_NO_SUBNETS,
                L.syncBannerFor(new IntranetSyncState(false, true, IntranetSyncLogic.MSG_NO_SUBNETS,
                        Collections.<IntranetSyncLogic.MatchedHost>emptyList(), 0, 0, 0)));
        eq("横幅状态 完成", "发现 1 个网页服务（新增 1）",
                L.syncBannerFor(new IntranetSyncState(false, true, "", Collections.singletonList(mh), 1, 0, 1)));
        eq("横幅状态 未开始", "", L.syncBannerFor(new IntranetSyncState()));
        eq("扫描中文案", "正在扫描内网网段，请稍候…", IntranetSyncLogic.MSG_SCANNING_BANNER);
        eq("失败兜底文案", "同步失败，请重试", IntranetSyncLogic.MSG_SYNC_FAILED);
        // ---------------- 同步结果面板空态文案（未开始 / 扫描中 / 失败 / 完成无匹配，与 macOS / Windows / HarmonyOS 对齐）
        eq("结果空态 未开始", "还没有同步结果", L.syncResultEmptyText(new IntranetSyncState()));
        eq("结果空态 扫描中", IntranetSyncLogic.MSG_SCANNING_BANNER,
                L.syncResultEmptyText(new IntranetSyncState(true, false, "", Collections.<IntranetSyncLogic.MatchedHost>emptyList(), 0, 0, 0)));
        eq("结果空态 失败", IntranetSyncLogic.MSG_SYNC_FAILED,
                L.syncResultEmptyText(new IntranetSyncState(false, true, IntranetSyncLogic.MSG_SYNC_FAILED,
                        Collections.<IntranetSyncLogic.MatchedHost>emptyList(), 0, 0, 0)));
        eq("结果空态 完成无匹配", "未发现与已保存主机指纹一致的内网设备",
                L.syncResultEmptyText(new IntranetSyncState(false, true, "",
                        Collections.<IntranetSyncLogic.MatchedHost>emptyList(), 0, 0, 0)));

        // ---------------- 同步结果面板（摘要 / 每主机服务名 / 行副标题，与 macOS / Windows / HarmonyOS 对齐）
        eq("结果 摘要", "发现 2 台匹配主机 · 新增 1 个网页服务 · 更新 3 个网页服务", L.syncSummary(2, 1, 3));
        eq("结果 摘要 零值", "发现 1 台匹配主机 · 新增 0 个网页服务 · 更新 0 个网页服务", L.syncSummary(1, 0, 0));
        Tunnel ts1 = tunnel("t1", "h1", 8080, 18080, "", null, "隧道名");
        List<IntranetService> intras = Arrays.asList(
                service("a", "192.168.1.10", 8080, "http", "网页标题", "我的服务", "h1", ""),
                service("b", "192.168.1.10", 8081, "http", "网页标题", "", "h1", "t1"),
                service("c", "192.168.1.10", 80, "http", "网页标题", "", "h1", "missing"),
                service("d", "192.168.1.10", 81, "http", "", "", "h1", "missing"),
                service("e", "192.168.1.10", 82, "http", "网页标题", "我的服务", "h1", ""),
                service("f", "10.0.0.9", 80, "http", "乙网页", "", "h2", ""));
        eq("结果 主机服务名", "[我的服务, 隧道名, 网页标题, 192.168.1.10:81]",
                L.intranetNamesForHost("h1", intras, Arrays.asList(ts1)).toString());
        eq("结果 其他主机服务名", "[乙网页]", L.intranetNamesForHost("h2", intras, Arrays.asList(ts1)).toString());
        eq("结果 主机无服务", "[]", L.intranetNamesForHost("h9", intras, Arrays.asList(ts1)).toString());
        eq("结果 行副标题", "10.0.0.9 · 乙网页", L.matchSubtitle("10.0.0.9", Collections.singletonList("乙网页")));
        eq("结果 行副标题 无服务名", "10.0.0.9", L.matchSubtitle("10.0.0.9", Collections.<String>emptyList()));
        eq("结果 行副标题 空白服务名", "10.0.0.9", L.matchSubtitle("10.0.0.9", Arrays.asList(" ", "")));
        eq("结果 行副标题 多服务名", "10.0.0.9 · 服务一、服务二",
                L.matchSubtitle("10.0.0.9", Arrays.asList(" 服务一 ", "服务二")));
        eq("结果 行副标题 ip:port 回退", "192.168.1.20 · 8080 端口",
                L.matchSubtitle("192.168.1.20", Collections.singletonList("192.168.1.20:8080")));
        eq("结果 行副标题 回退与正常名混合", "192.168.1.20 · 8080 端口、家庭相册服务",
                L.matchSubtitle("192.168.1.20", Arrays.asList("192.168.1.20:8080", "家庭相册服务")));
        eq("结果 行副标题 非纯数字端口保留原样", "192.168.1.20 · 192.168.1.20:abc",
                L.matchSubtitle("192.168.1.20", Collections.singletonList("192.168.1.20:abc")));
        eq("结果 行副标题 其它主机前缀不动", "192.168.1.20 · 192.168.1.21:8080",
                L.matchSubtitle("192.168.1.20", Collections.singletonList("192.168.1.21:8080")));

        // ---------------- 搜索
        Tunnel src = tunnel("t1", "h1", 8080, 18080, "", null, "隧道名");
        IntranetService s = service("i", "192.168.1.10", 8080, "http", "网页标题", "服务名", "h1", "t1");
        ok("搜索 内网 name", L.intranetMatchesQuery(s, src, "服务名"));
        ok("搜索 内网 来源隧道名", L.intranetMatchesQuery(s, src, "隧道名"));
        ok("搜索 内网 title", L.intranetMatchesQuery(s, src, "网页标题"));
        ok("搜索 内网 host", L.intranetMatchesQuery(s, src, "192.168.1.10"));
        ok("搜索 内网 未命中", !L.intranetMatchesQuery(s, src, "不存在"));
        ok("搜索 内网 web.title", L.intranetMatchesQuery(
                service("i2", "10.0.0.1", 80, "http", "", "", "h1", "t9"),
                tunnel("t9", "h1", 80, 1, "", web("站点标题"), ""), "站点标题"));
        Tunnel tw = tunnel("tw", "h1", 80, 18081, "", web("站点标题"), "");
        ok("搜索 隧道 web.title", L.tunnelMatchesQuery(tw, h1, "站点标题"));
        ok("搜索 隧道 name", L.tunnelMatchesQuery(named, h1, "隧道名"));
        ok("搜索 隧道 未命中", !L.tunnelMatchesQuery(tw, h1, "不存在"));

        // ---------------- 指纹格式
        byte[] blob = "ssh-ed25519-test-blob".getBytes(StandardCharsets.UTF_8);
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(blob);
        String expectedFp = "SHA256:" + Base64.getEncoder().withoutPadding().encodeToString(digest);
        String fp = L.fingerprintOfHostKey(blob);
        eq("指纹 格式", expectedFp, fp);
        ok("指纹 无 = 填充", !fp.contains("="));
        ok("指纹 SHA256: 前缀", fp.startsWith("SHA256:"));

        System.out.println("IntranetSyncLogicTest: " + passed + " passed, " + failed + " failed");
        if (failed != 0) System.exit(1);
    }

    static void SyncAndAssert(IntranetSyncLogic L, List<IntranetService> list, Host host, Tunnel tunnel,
                              String ip, String targetHost, int targetPort, String scheme, String title,
                              kotlin.jvm.functions.Function0<String> ids) {
        IntranetSyncLogic.SyncTarget t = new IntranetSyncLogic.SyncTarget(host, tunnel, ip, targetHost, targetPort);
        eq("upsert 采纳", IntranetSyncLogic.UpsertKind.UPDATED, L.applyProbe(list, t, scheme, title, ids));
    }
}
