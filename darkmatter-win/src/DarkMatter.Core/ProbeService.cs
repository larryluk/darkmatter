using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace DarkMatter.Core
{
    public sealed class ProbeResult
    {
        public bool Alive { get; set; }
        public bool Web { get; set; }
        public string Scheme { get; set; }
        public string Title { get; set; }
        public int Status { get; set; }
        public int LatencyMs { get; set; }
        public string Error { get; set; }
        public bool TimedOut { get; set; }
        public bool WebConclusive { get; set; }

        public ProbeResult()
        {
            Scheme = "";
            Title = "";
            Error = "";
            WebConclusive = true;
        }

        public ProbeResult(bool alive, bool web, string scheme, string title, int status, int latencyMs, string error,
            bool timedOut = false, bool webConclusive = true)
        {
            Alive = alive;
            Web = web;
            Scheme = scheme ?? "";
            Title = title ?? "";
            Status = status;
            LatencyMs = latencyMs;
            Error = error ?? "";
            TimedOut = timedOut;
            WebConclusive = webConclusive;
        }
    }

    public sealed class ProbeFailureTracker
    {
        private readonly Dictionary<string, int> counts = new Dictionary<string, int>();
        public int Limit { get; private set; }

        public ProbeFailureTracker(int limit = ProbeService.MaxConsecutiveFailures)
        {
            Limit = Math.Max(1, limit);
        }

        public int RecordFailure(string id)
        {
            int cur;
            if (!counts.TryGetValue(id, out cur)) cur = 0;
            int next = cur + 1;
            counts[id] = next;
            return next;
        }

        public void RecordSuccess(string id)
        {
            counts[id] = 0;
        }

        public bool ShouldDisconnect(string id)
        {
            int cur;
            return counts.TryGetValue(id, out cur) && cur >= Limit;
        }

        public int ConsecutiveFailures(string id)
        {
            int cur;
            return counts.TryGetValue(id, out cur) ? cur : 0;
        }

        public void Reset(string id)
        {
            counts.Remove(id);
        }
    }

    /// <summary>Result of a direct (no SSH) intranet web probe.</summary>
    public sealed class IntranetProbeResult
    {
        public bool Ok { get; set; }
        public string Scheme { get; set; } = "";
        public string Title { get; set; } = "";
        public string Error { get; set; } = "";
    }

    public static class ProbeService
    {
        public const double TcpTimeout = 5.0;
        public const double HttpTimeout = 6.0;
        public const double HttpsRequestTimeout = 8.0;
        public const double HttpsResourceTimeout = 10.0;
        public const int MaxConsecutiveFailures = 3;

        static ProbeService()
        {
            try
            {
                ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12 | SecurityProtocolType.Tls11 | SecurityProtocolType.Tls;
            }
            catch { }
            try { ServicePointManager.Expect100Continue = false; } catch { }
        }

        public static async Task<ProbeResult> Probe(int port, string scheme, bool wantHttp,
            double tcpTimeout = TcpTimeout,
            double httpTimeout = HttpTimeout,
            double httpsRequestTimeout = HttpsRequestTimeout,
            double httpsResourceTimeout = HttpsResourceTimeout)
        {
            var sw = Stopwatch.StartNew();
            var tcp = NetUtil.TcpCheck("127.0.0.1", port, tcpTimeout);
            int tcpMs = Math.Max(1, (int)sw.ElapsedMilliseconds);
            if (tcp != TCPStatus.Ok)
            {
                bool isTimeout = tcp == TCPStatus.Timeout;
                return new ProbeResult(false, false, scheme, "", 0, 0, "无法连接本地端口", isTimeout, !isTimeout);
            }
            if (!wantHttp)
            {
                return new ProbeResult(true, false, scheme, "", 0, tcpMs, "");
            }
            if (scheme == "https")
            {
                return await HttpsProbe(port, tcpMs, httpsRequestTimeout, httpsResourceTimeout).ConfigureAwait(false);
            }
            var start = Stopwatch.StartNew();
            var outcome = await Task.Run(() => RawHttp(port, httpTimeout)).ConfigureAwait(false);
            if (outcome.Kind == RawOutcomeKind.Response)
            {
                int ms = Math.Max(1, (int)start.ElapsedMilliseconds);
                var title = ExtractTitle(outcome.Body) ?? "网页服务";
                return new ProbeResult(true, true, scheme, title, outcome.Status, ms, "");
            }
            if (outcome.Kind == RawOutcomeKind.Timeout)
            {
                return new ProbeResult(true, false, scheme, "", 0, tcpMs, "", true, false);
            }
            return new ProbeResult(true, false, scheme, "", 0, tcpMs, "");
        }

        // ---------- intranet direct HTTP(S) probe (never SSH, never a local forward) ----------

        /// <summary>
        /// Probes host:port directly: TCP check, then plain HTTP, then HTTPS (certificate ignored).
        /// Only an HTTP(S) response counts as a web service.
        /// </summary>
        public static async Task<IntranetProbeResult> ProbeIntranetAsync(string host, int port)
        {
            string h = (host ?? "").Trim();
            var tcp = NetUtil.TcpCheck(h, port, TcpTimeout);
            if (tcp != TCPStatus.Ok)
            {
                bool timeout = tcp == TCPStatus.Timeout;
                return new IntranetProbeResult
                {
                    Ok = false,
                    Error = timeout ? "探测超时，请检查 IP 和端口" : "无法连接该地址，请检查 IP 和端口"
                };
            }

            bool anyTimeout = false;
            bool sawNonHttp = false;

            var http = await Task.Run(delegate { return RawHttpHost(h, port, HttpTimeout); }).ConfigureAwait(false);
            if (http.Kind == RawOutcomeKind.Response)
            {
                return new IntranetProbeResult
                {
                    Ok = true,
                    Scheme = "http",
                    Title = ExtractTitle(http.Body) ?? "网页服务"
                };
            }
            if (http.Kind == RawOutcomeKind.Timeout) anyTimeout = true;
            else if (http.Kind == RawOutcomeKind.Invalid) sawNonHttp = true;

            var https = await HttpsProbeHostAsync(h, port, HttpsRequestTimeout).ConfigureAwait(false);
            if (https.Ok)
            {
                return new IntranetProbeResult
                {
                    Ok = true,
                    Scheme = "https",
                    Title = string.IsNullOrEmpty(https.Title) ? "网页服务" : https.Title
                };
            }
            if (https.TimedOut) anyTimeout = true;

            if (sawNonHttp) return new IntranetProbeResult { Ok = false, Error = "该地址不是网页服务，无法创建" };
            if (anyTimeout) return new IntranetProbeResult { Ok = false, Error = "探测超时，请检查 IP 和端口" };
            return new IntranetProbeResult { Ok = false, Error = "无法连接该地址，请检查 IP 和端口" };
        }

        private sealed class HttpsRemoteOutcome
        {
            public bool Ok;
            public bool TimedOut;
            public string Title = "";
        }

        private static async Task<HttpsRemoteOutcome> HttpsProbeHostAsync(string host, int port, double timeout)
        {
            var task = Task.Run(delegate { return HttpsProbeHostSync(host, port, timeout); });
            int guardMs = (int)Math.Max(1, timeout * 1000) + 1500;
            var completed = await Task.WhenAny(task, Task.Delay(guardMs)).ConfigureAwait(false);
            if (completed != task)
            {
                var _ = task.ContinueWith(t => { var ignored = t.Exception; }, TaskContinuationOptions.OnlyOnFaulted);
                return new HttpsRemoteOutcome { Ok = false, TimedOut = true };
            }
            return await task.ConfigureAwait(false);
        }

        private static HttpsRemoteOutcome HttpsProbeHostSync(string host, int port, double timeout)
        {
            int timeoutMs = (int)Math.Max(1, timeout * 1000);
            try
            {
                string h = host.IndexOf(':') >= 0 ? "[" + host + "]" : host;
                string url = "https://" + h + ":" + port.ToString(CultureInfo.InvariantCulture) + "/";
                var req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "GET";
                req.Timeout = timeoutMs;
                req.ReadWriteTimeout = timeoutMs;
                req.Proxy = null;
                req.CookieContainer = new CookieContainer();
                req.KeepAlive = false;
                req.AllowAutoRedirect = true;
                req.UserAgent = "Mozilla/5.0 (Windows NT 10.0) DarkMatter/1.2";
                try { req.Host = host; } catch { }
                req.ServerCertificateValidationCallback = delegate(object sender, System.Security.Cryptography.X509Certificates.X509Certificate cert,
                    System.Security.Cryptography.X509Certificates.X509Chain chain, System.Net.Security.SslPolicyErrors errors)
                {
                    return true;
                };
                try
                {
                    using (var resp = (HttpWebResponse)req.GetResponse())
                    {
                        return HttpsOutcomeFromResponse(resp);
                    }
                }
                catch (WebException wex)
                {
                    var errResp = wex.Response as HttpWebResponse;
                    if (errResp != null)
                    {
                        // Any HTTP response (including 401/403/404) means the endpoint is a web service.
                        using (errResp) { return HttpsOutcomeFromResponse(errResp); }
                    }
                    bool timedOut = wex.Status == WebExceptionStatus.Timeout || wex.Status == WebExceptionStatus.RequestCanceled;
                    if (!timedOut && wex.InnerException != null)
                    {
                        var se = wex.InnerException as SocketException;
                        if (se != null && se.SocketErrorCode == SocketError.TimedOut) timedOut = true;
                        if (wex.InnerException is IOException && (wex.InnerException.Message ?? "").ToLowerInvariant().Contains("timed out")) timedOut = true;
                    }
                    return new HttpsRemoteOutcome { Ok = false, TimedOut = timedOut };
                }
            }
            catch (Exception ex)
            {
                bool timedOut = (ex.Message ?? "").ToLowerInvariant().Contains("timeout") || (ex.Message ?? "").Contains("超时");
                return new HttpsRemoteOutcome { Ok = false, TimedOut = timedOut };
            }
        }

        private static HttpsRemoteOutcome HttpsOutcomeFromResponse(HttpWebResponse resp)
        {
            string body = "";
            try { body = ReadStreamPrefix(resp.GetResponseStream(), 256 * 1024); } catch { }
            string title = ExtractTitle(body);
            return new HttpsRemoteOutcome
            {
                Ok = true,
                TimedOut = false,
                Title = string.IsNullOrEmpty(title) ? "网页服务" : title
            };
        }

        private static IPAddress ResolveHostAddress(string host)
        {
            IPAddress ip;
            if (IPAddress.TryParse(host, out ip)) return ip;
            try
            {
                var addrs = Dns.GetHostAddresses(host);
                if (addrs != null && addrs.Length > 0)
                {
                    for (int i = 0; i < addrs.Length; i++)
                    {
                        if (addrs[i].AddressFamily == AddressFamily.InterNetwork) return addrs[i];
                    }
                    return addrs[0];
                }
            }
            catch { }
            return null;
        }

        private static RawOutcome RawHttpHost(string host, int port, double timeout)
        {
            int deadlineMs = (int)Math.Max(1, timeout * 1000);
            Socket sock = null;
            try
            {
                var addr = ResolveHostAddress(host);
                if (addr == null) return new RawOutcome { Kind = RawOutcomeKind.ConnectFail };
                sock = new Socket(addr.AddressFamily, SocketType.Stream, ProtocolType.Tcp);
                var ar = sock.BeginConnect(addr, port, null, null);
                if (!ar.AsyncWaitHandle.WaitOne(deadlineMs)) return new RawOutcome { Kind = RawOutcomeKind.Timeout };
                try { sock.EndConnect(ar); }
                catch { return new RawOutcome { Kind = RawOutcomeKind.ConnectFail }; }

                string req = "GET / HTTP/1.1\r\nHost: " + host + "\r\nUser-Agent: DarkMatter/1.2\r\nAccept: */*\r\nConnection: close\r\n\r\n";
                var reqBytes = Encoding.ASCII.GetBytes(req);
                try { sock.Send(reqBytes); }
                catch { return new RawOutcome { Kind = RawOutcomeKind.ConnectFail }; }

                var data = new MemoryStream();
                var buf = new byte[4096];
                var sw = Stopwatch.StartNew();
                bool timedOut = false;
                bool peerClosed = false;
                while (data.Length < 512 * 1024)
                {
                    int remain = deadlineMs - (int)sw.ElapsedMilliseconds;
                    if (remain <= 0) { timedOut = true; break; }
                    try
                    {
                        sock.ReceiveTimeout = Math.Max(10, remain);
                        int n = sock.Receive(buf);
                        if (n <= 0) { peerClosed = true; break; }
                        data.Write(buf, 0, n);
                    }
                    catch (SocketException se)
                    {
                        if (se.SocketErrorCode == SocketError.TimedOut || se.SocketErrorCode == SocketError.WouldBlock)
                        {
                            timedOut = true;
                            break;
                        }
                        peerClosed = true;
                        break;
                    }
                    int len = (int)data.Length;
                    int checkLen = Math.Min(len, 256);
                    var headBytes = data.GetBuffer();
                    var head = Latin1(headBytes, 0, checkLen);
                    int nl = head.IndexOf('\n');
                    if (nl >= 0)
                    {
                        var first = head.Substring(0, nl).Trim();
                        if (!first.StartsWith("HTTP/", StringComparison.Ordinal))
                        {
                            return new RawOutcome { Kind = RawOutcomeKind.Invalid };
                        }
                    }
                }

                var all = data.ToArray();
                var sep = new byte[] { 13, 10, 13, 10 };
                int sepIdx = IndexOfBytes(all, sep);
                string headerText;
                byte[] bodyBytes;
                if (sepIdx >= 0)
                {
                    headerText = Encoding.UTF8.GetString(all, 0, sepIdx);
                    int bodyStart = sepIdx + 4;
                    int bodyLen = all.Length - bodyStart;
                    bodyBytes = new byte[bodyLen];
                    Buffer.BlockCopy(all, bodyStart, bodyBytes, 0, bodyLen);
                }
                else
                {
                    headerText = Encoding.UTF8.GetString(all);
                    bodyBytes = new byte[0];
                }
                string firstLine = headerText;
                int lf = firstLine.IndexOf('\n');
                if (lf >= 0) firstLine = firstLine.Substring(0, lf);
                firstLine = firstLine.Trim();
                var parts = firstLine.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                int status;
                if (parts.Length < 2 || !parts[0].StartsWith("HTTP/", StringComparison.Ordinal) ||
                    !int.TryParse(parts[1], NumberStyles.Integer, CultureInfo.InvariantCulture, out status))
                {
                    if (timedOut && !peerClosed) return new RawOutcome { Kind = RawOutcomeKind.Timeout };
                    return new RawOutcome { Kind = RawOutcomeKind.Invalid };
                }
                string body;
                if (headerText.ToLowerInvariant().Contains("transfer-encoding: chunked"))
                {
                    body = DecodeChunkedData(bodyBytes);
                }
                else
                {
                    body = DecodeText(bodyBytes);
                }
                return new RawOutcome { Kind = RawOutcomeKind.Response, Status = status, Body = body };
            }
            catch
            {
                return new RawOutcome { Kind = RawOutcomeKind.ConnectFail };
            }
            finally
            {
                if (sock != null) { try { sock.Close(); } catch { } }
            }
        }

        private static async Task<ProbeResult> HttpsProbe(int port, int tcpMs, double requestTimeout, double resourceTimeout)
        {
            var task = Task.Run(() => HttpsRequestSync(port, tcpMs, requestTimeout));
            int resourceMs = (int)Math.Max(1, resourceTimeout * 1000);
            var completed = await Task.WhenAny(task, Task.Delay(resourceMs)).ConfigureAwait(false);
            if (completed != task)
            {
                // Observe a late fault so it cannot become an unobserved exception.
                var _ = task.ContinueWith(t => { var ignored = t.Exception; }, TaskContinuationOptions.OnlyOnFaulted);
                return new ProbeResult(true, false, "https", "", 0, tcpMs, "请求超时", true, false);
            }
            return await task.ConfigureAwait(false);
        }

        private static ProbeResult HttpsRequestSync(int port, int tcpMs, double requestTimeout)
        {
            var start = Stopwatch.StartNew();
            try
            {
                string url = "https://127.0.0.1:" + port.ToString(CultureInfo.InvariantCulture) + "/";
                var req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "GET";
                int timeoutMs = (int)Math.Max(1, requestTimeout * 1000);
                req.Timeout = timeoutMs;
                req.ReadWriteTimeout = timeoutMs;
                req.Proxy = null;
                req.CookieContainer = new CookieContainer();
                req.KeepAlive = false;
                req.AllowAutoRedirect = true;
                req.UserAgent = "Mozilla/5.0 (Windows NT 10.0) DarkMatter/1.1";
                req.ServerCertificateValidationCallback = delegate(object sender, System.Security.Cryptography.X509Certificates.X509Certificate cert,
                    System.Security.Cryptography.X509Certificates.X509Chain chain, System.Net.Security.SslPolicyErrors errors)
                {
                    return true;
                };
                using (var resp = (HttpWebResponse)req.GetResponse())
                {
                    int ms = Math.Max(1, (int)start.ElapsedMilliseconds);
                    string body = ReadStreamPrefix(resp.GetResponseStream(), 256 * 1024);
                    var title = ExtractTitle(body) ?? "网页服务";
                    return new ProbeResult(true, true, "https", title, (int)resp.StatusCode, ms, "");
                }
            }
            catch (WebException wex)
            {
                bool timedOut = wex.Status == WebExceptionStatus.Timeout || wex.Status == WebExceptionStatus.RequestCanceled;
                if (!timedOut && wex.InnerException != null)
                {
                    var se = wex.InnerException as SocketException;
                    if (se != null && se.SocketErrorCode == SocketError.TimedOut) timedOut = true;
                    if (wex.InnerException is IOException && (wex.InnerException.Message ?? "").ToLowerInvariant().Contains("timed out")) timedOut = true;
                }
                return new ProbeResult(true, false, "https", "", 0, tcpMs, wex.Message ?? "", timedOut, !timedOut);
            }
            catch (Exception ex)
            {
                bool timedOut = (ex.Message ?? "").ToLowerInvariant().Contains("timeout") || (ex.Message ?? "").Contains("超时");
                return new ProbeResult(true, false, "https", "", 0, tcpMs, ex.Message ?? "", timedOut, !timedOut);
            }
        }

        private static string ReadStreamPrefix(Stream stream, int maxBytes)
        {
            if (stream == null) return "";
            var ms = new MemoryStream();
            var buf = new byte[8192];
            try
            {
                while (ms.Length < maxBytes)
                {
                    int want = (int)Math.Min(buf.Length, maxBytes - ms.Length);
                    int n = stream.Read(buf, 0, want);
                    if (n <= 0) break;
                    ms.Write(buf, 0, n);
                }
            }
            catch { }
            var bytes = ms.ToArray();
            try
            {
                var strict = new UTF8Encoding(false, true);
                return strict.GetString(bytes);
            }
            catch
            {
                return "";
            }
        }

        private enum RawOutcomeKind { Response, Timeout, Invalid, ConnectFail }

        private sealed class RawOutcome
        {
            public RawOutcomeKind Kind;
            public int Status;
            public string Body;
        }

        private static string Latin1(byte[] bytes, int offset, int count)
        {
            var chars = new char[count];
            for (int i = 0; i < count; i++) chars[i] = (char)bytes[offset + i];
            return new string(chars);
        }

        private static int IndexOfBytes(byte[] haystack, byte[] needle)
        {
            if (haystack == null || needle == null || needle.Length == 0 || haystack.Length < needle.Length) return -1;
            int limit = haystack.Length - needle.Length;
            for (int i = 0; i <= limit; i++)
            {
                bool ok = true;
                for (int j = 0; j < needle.Length; j++)
                {
                    if (haystack[i + j] != needle[j]) { ok = false; break; }
                }
                if (ok) return i;
            }
            return -1;
        }

        private static RawOutcome RawHttp(int port, double timeout)
        {
            int deadlineMs = (int)Math.Max(1, timeout * 1000);
            Socket sock = null;
            try
            {
                sock = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp);
                var ar = sock.BeginConnect(IPAddress.Loopback, port, null, null);
                if (!ar.AsyncWaitHandle.WaitOne(deadlineMs)) return new RawOutcome { Kind = RawOutcomeKind.Timeout };
                try { sock.EndConnect(ar); }
                catch { return new RawOutcome { Kind = RawOutcomeKind.Invalid }; }

                string req = "GET / HTTP/1.1\r\nHost: 127.0.0.1\r\nUser-Agent: DarkMatter/1.1\r\nAccept: */*\r\nConnection: close\r\n\r\n";
                var reqBytes = Encoding.ASCII.GetBytes(req);
                try { sock.Send(reqBytes); }
                catch { return new RawOutcome { Kind = RawOutcomeKind.Invalid }; }

                var data = new MemoryStream();
                var buf = new byte[4096];
                var sw = Stopwatch.StartNew();
                bool timedOut = false;
                bool peerClosed = false;
                while (data.Length < 512 * 1024)
                {
                    int remain = deadlineMs - (int)sw.ElapsedMilliseconds;
                    if (remain <= 0) { timedOut = true; break; }
                    try
                    {
                        sock.ReceiveTimeout = Math.Max(10, remain);
                        int n = sock.Receive(buf);
                        if (n <= 0) { peerClosed = true; break; }
                        data.Write(buf, 0, n);
                    }
                    catch (SocketException se)
                    {
                        if (se.SocketErrorCode == SocketError.TimedOut || se.SocketErrorCode == SocketError.WouldBlock)
                        {
                            timedOut = true;
                            break;
                        }
                        peerClosed = true;
                        break;
                    }
                    int len = (int)data.Length;
                    int checkLen = Math.Min(len, 256);
                    var headBytes = data.GetBuffer();
                    var head = Latin1(headBytes, 0, checkLen);
                    int nl = head.IndexOf('\n');
                    if (nl >= 0)
                    {
                        var first = head.Substring(0, nl).Trim();
                        if (!first.StartsWith("HTTP/", StringComparison.Ordinal))
                        {
                            return new RawOutcome { Kind = RawOutcomeKind.Invalid };
                        }
                    }
                }

                var all = data.ToArray();
                var sep = new byte[] { 13, 10, 13, 10 };
                int sepIdx = IndexOfBytes(all, sep);
                string headerText;
                byte[] bodyBytes;
                if (sepIdx >= 0)
                {
                    headerText = Encoding.UTF8.GetString(all, 0, sepIdx);
                    int bodyStart = sepIdx + 4;
                    int bodyLen = all.Length - bodyStart;
                    bodyBytes = new byte[bodyLen];
                    Buffer.BlockCopy(all, bodyStart, bodyBytes, 0, bodyLen);
                }
                else
                {
                    headerText = Encoding.UTF8.GetString(all);
                    bodyBytes = new byte[0];
                }
                string firstLine = headerText;
                int lf = firstLine.IndexOf('\n');
                if (lf >= 0) firstLine = firstLine.Substring(0, lf);
                firstLine = firstLine.Trim();
                var parts = firstLine.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                int status;
                if (parts.Length < 2 || !parts[0].StartsWith("HTTP/", StringComparison.Ordinal) ||
                    !int.TryParse(parts[1], NumberStyles.Integer, CultureInfo.InvariantCulture, out status))
                {
                    if (timedOut && !peerClosed) return new RawOutcome { Kind = RawOutcomeKind.Timeout };
                    return new RawOutcome { Kind = RawOutcomeKind.Invalid };
                }
                string body;
                if (headerText.ToLowerInvariant().Contains("transfer-encoding: chunked"))
                {
                    body = DecodeChunkedData(bodyBytes);
                }
                else
                {
                    body = DecodeText(bodyBytes);
                }
                return new RawOutcome { Kind = RawOutcomeKind.Response, Status = status, Body = body };
            }
            catch
            {
                return new RawOutcome { Kind = RawOutcomeKind.Invalid };
            }
            finally
            {
                if (sock != null) { try { sock.Close(); } catch { } }
            }
        }

        private static string DecodeText(byte[] bodyBytes)
        {
            if (bodyBytes == null || bodyBytes.Length == 0) return "";
            try
            {
                var strict = new UTF8Encoding(false, true);
                return strict.GetString(bodyBytes);
            }
            catch
            {
                return Latin1(bodyBytes, 0, bodyBytes.Length);
            }
        }

        private static string DecodeChunkedData(byte[] bytes)
        {
            var outBytes = new List<byte>();
            int i = 0;
            while (i < bytes.Length)
            {
                int j = i;
                while (j < bytes.Length && bytes[j] != 13 && bytes[j] != 10) j++;
                if (j >= bytes.Length) break;
                string line = Encoding.UTF8.GetString(bytes, i, j - i);
                string sizeStr = line.Trim();
                int semi = sizeStr.IndexOf(';');
                if (semi >= 0) sizeStr = sizeStr.Substring(0, semi);
                int size;
                if (!int.TryParse(sizeStr, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out size) || size <= 0) break;
                int k = j;
                while (k < bytes.Length && (bytes[k] == 13 || bytes[k] == 10)) k++;
                int end = Math.Min(bytes.Length, k + size);
                for (int x = k; x < end; x++) outBytes.Add(bytes[x]);
                i = end;
                while (i < bytes.Length && (bytes[i] == 13 || bytes[i] == 10)) i++;
            }
            return Encoding.UTF8.GetString(outBytes.ToArray());
        }

        public static string ExtractTitle(string html)
        {
            if (string.IsNullOrEmpty(html)) return null;
            Match m = Regex.Match(html, "<title[^>]*>", RegexOptions.IgnoreCase);
            if (!m.Success) return null;
            int contentStart = m.Index + m.Length;
            int close = html.IndexOf("</title>", contentStart, StringComparison.OrdinalIgnoreCase);
            if (close < 0) return null;
            string t = html.Substring(contentStart, close - contentStart).Trim();
            t = t.Replace("&amp;", "&").Replace("&lt;", "<").Replace("&gt;", ">");
            if (t.Length == 0) return null;
            if (t.Length > 80) t = t.Substring(0, 80);
            return t;
        }
    }
}
