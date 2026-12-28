using System;
using System.Threading.Tasks;
using DarkMatter.Core;

namespace DarkMatter.Tests
{
    internal static class ProbeTests
    {
        public static async Task Run()
        {
            Program.Section("probe service constants");
            Program.Check(ProbeService.TcpTimeout == 5.0 && ProbeService.HttpTimeout == 6.0, "ProbeService TCP/HTTP 超时 5s/6s");
            Program.Check(ProbeService.HttpsRequestTimeout == 8.0 && ProbeService.HttpsResourceTimeout == 10.0, "ProbeService HTTPS 超时 8s/10s");
            Program.Check(ProbeService.MaxConsecutiveFailures == 3, "连续失败阈值 3");
            var legacy = new ProbeResult(true, false, "http", "", 0, 1, "");
            Program.Check(!legacy.TimedOut && legacy.WebConclusive, "ProbeResult 默认 timedOut=false webConclusive=true");
            var empty = new ProbeResult();
            Program.Check(!empty.Alive && !empty.Web && !empty.TimedOut && empty.Scheme == "" && empty.Title == "" && empty.Error == "", "ProbeResult 无参构造默认字段");

            Program.Section("probe failure tolerance");
            var tracker = new ProbeFailureTracker();
            Program.Check(tracker.Limit == 3, "ProbeFailureTracker 默认 Limit=3");
            Program.Check(tracker.RecordFailure("t1") == 1 && !tracker.ShouldDisconnect("t1"), "连续失败 1 次不断开");
            Program.Check(tracker.RecordFailure("t1") == 2 && !tracker.ShouldDisconnect("t1"), "连续失败 2 次不断开");
            Program.Check(tracker.RecordFailure("t1") == 3 && tracker.ShouldDisconnect("t1"), "连续失败 3 次断开");
            tracker.RecordSuccess("t1");
            Program.Check(tracker.ConsecutiveFailures("t1") == 0 && !tracker.ShouldDisconnect("t1"), "成功一次清零");
            tracker.RecordFailure("t1");
            Program.Check(!tracker.ShouldDisconnect("t1"), "清零后重新计数");
            Program.Check(tracker.RecordFailure("t2") == 1 && !tracker.ShouldDisconnect("t2") && tracker.ConsecutiveFailures("t1") == 1, "每条隧道计数独立");
            tracker.Reset("t1");
            Program.Check(tracker.ConsecutiveFailures("t1") == 0 && tracker.ConsecutiveFailures("t2") == 1, "Reset 清除单条隧道计数");
            var tracker2 = new ProbeFailureTracker(2);
            tracker2.RecordFailure("x");
            Program.Check(!tracker2.ShouldDisconnect("x"), "自定义 Limit=2 首次不断开");
            tracker2.RecordFailure("x");
            Program.Check(tracker2.ShouldDisconnect("x"), "自定义 Limit=2 二次断开");

            Program.Section("probe extract title");
            Program.Check(ProbeService.ExtractTitle("<html><head><title>FileBrowser</title></head></html>") == "FileBrowser", "ExtractTitle 基本解析");
            Program.Check(ProbeService.ExtractTitle("<title>  A &amp; B  </title>") == "A & B", "ExtractTitle 去空白并反转义");
            Program.Check(ProbeService.ExtractTitle("<TITLE>Upper</TITLE>") == "Upper", "ExtractTitle 大小写不敏感");
            Program.Check(ProbeService.ExtractTitle("<html></html>") == null, "ExtractTitle 无 title 返回 null");
            Program.Check(ProbeService.ExtractTitle(null) == null, "ExtractTitle null 返回 null");
            var longTitle = new string('T', 120);
            var extracted = ProbeService.ExtractTitle("<title>" + longTitle + "</title>");
            Program.Check(extracted != null && extracted.Length == 80, "ExtractTitle 截断到 80 字符 (got=" + (extracted == null ? -1 : extracted.Length) + ")");

            Program.Section("probe offline classification");
            var unusedPort = TestUtil.FreePort();
            Program.Check(unusedPort > 0, "分配空闲本地端口");
            // Windows 上未监听回环端口的 RST 约 2 秒后才到达，使用默认 5 秒 tcpTimeout
            var refused = await ProbeService.Probe(unusedPort, "http", true, ProbeService.TcpTimeout, 2.0);
            Program.Check(!refused.Alive && !refused.TimedOut && refused.WebConclusive && refused.Error == "无法连接本地端口", "本地端口拒绝连接为明确失败: alive=" + refused.Alive + " timedOut=" + refused.TimedOut + " conclusive=" + refused.WebConclusive + " err=" + refused.Error);

            using (var stalled = new OneShotServer(null, 1200))
            {
                var slow = await ProbeService.Probe(stalled.Port, "http", true, 1.0, 0.3);
                Program.Check(slow.Alive && !slow.Web && slow.TimedOut && !slow.WebConclusive, "HTTP 响应超时标记 timedOut 且结论不明确: alive=" + slow.Alive + " web=" + slow.Web + " timedOut=" + slow.TimedOut + " conclusive=" + slow.WebConclusive);
            }

            using (var nonHttp = new OneShotServer("SSH-2.0-OpenSSH\r\n", 0))
            {
                var p = await ProbeService.Probe(nonHttp.Port, "http", true, 1.0, 1.0);
                Program.Check(p.Alive && !p.Web && !p.TimedOut && p.WebConclusive, "非 HTTP 响应为明确非网页结论: alive=" + p.Alive + " web=" + p.Web + " timedOut=" + p.TimedOut + " conclusive=" + p.WebConclusive);
            }

            using (var web = new OneShotServer("HTTP/1.1 200 OK\r\nContent-Length: 38\r\nConnection: close\r\n\r\n<html><title>FileBrowser</title></html>", 0))
            {
                var p = await ProbeService.Probe(web.Port, "http", true, 1.0, 1.0);
                Program.Check(p.Alive && p.Web && p.Title == "FileBrowser" && p.WebConclusive && !p.TimedOut, "HTTP 网页探测正常识别标题 (title=" + p.Title + " status=" + p.Status + " err=" + p.Error + ")");
                Program.Check(p.Status == 200 && p.Scheme == "http", "HTTP 探测状态码与协议");
            }
            using (var lightSrv = new OneShotServer("", 0))
            {
                var light = await ProbeService.Probe(lightSrv.Port, "http", false, 1.0, 1.0);
                Program.Check(light.Alive && !light.Web && !light.TimedOut && light.WebConclusive && string.IsNullOrEmpty(light.Error), "wantHttp=false 仅做 TCP 心跳: alive=" + light.Alive + " web=" + light.Web + " err=" + light.Error);
            }

            using (var webNoTitle = new OneShotServer("HTTP/1.1 200 OK\r\nContent-Length: 46\r\nConnection: close\r\n\r\n<html><head></head><body>no title</body></html>", 0))
            {
                var p = await ProbeService.Probe(webNoTitle.Port, "http", true, 1.0, 1.0);
                Program.Check(p.Alive && p.Web && p.WebConclusive, "无 title 的 HTTP 200 仍识别为网页 (title='" + p.Title + "')");
                Program.Check(p.Title == "网页服务" || p.Title == "", "无 title 时标题为空或兜底 网页服务 (got='" + p.Title + "')");
            }
        }
    }
}
