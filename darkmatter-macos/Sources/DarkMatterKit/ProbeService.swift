import Foundation
import Darwin

public struct ProbeResult {
    public let alive: Bool
    public let web: Bool
    public let scheme: String
    public let title: String
    public let status: Int
    public let latencyMs: Int
    public let error: String
    public let timedOut: Bool
    public let webConclusive: Bool

    public init(alive: Bool, web: Bool, scheme: String, title: String, status: Int, latencyMs: Int, error: String,
                timedOut: Bool = false, webConclusive: Bool = true) {
        self.alive = alive
        self.web = web
        self.scheme = scheme
        self.title = title
        self.status = status
        self.latencyMs = latencyMs
        self.error = error
        self.timedOut = timedOut
        self.webConclusive = webConclusive
    }
}

public struct IntranetProbeResult {
    public let ok: Bool
    public let scheme: String
    public let title: String
    public let error: String

    public init(ok: Bool, scheme: String = "http", title: String = "", error: String = "") {
        self.ok = ok
        self.scheme = scheme
        self.title = title
        self.error = error
    }
}

public struct ProbeFailureTracker {
    public let limit: Int
    private var counts: [String: Int] = [:]

    public init(limit: Int = ProbeService.maxConsecutiveFailures) {
        self.limit = max(1, limit)
    }

    @discardableResult
    public mutating func recordFailure(_ id: String) -> Int {
        let next = (counts[id] ?? 0) + 1
        counts[id] = next
        return next
    }

    public mutating func recordSuccess(_ id: String) {
        counts[id] = 0
    }

    public func shouldDisconnect(_ id: String) -> Bool {
        (counts[id] ?? 0) >= limit
    }

    public func consecutiveFailures(_ id: String) -> Int {
        counts[id] ?? 0
    }

    public mutating func reset(_ id: String) {
        counts.removeValue(forKey: id)
    }
}

private final class InsecureDelegate: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

public enum ProbeService {
    public static let tcpTimeout: TimeInterval = 5.0
    public static let httpTimeout: TimeInterval = 6.0
    public static let httpsRequestTimeout: TimeInterval = 8.0
    public static let httpsResourceTimeout: TimeInterval = 10.0
    public static let maxConsecutiveFailures = 3
    public static let intranetTcpTimeout: TimeInterval = 5.0
    public static let intranetHttpTimeout: TimeInterval = 6.0
    public static let intranetHttpsRequestTimeout: TimeInterval = 8.0
    public static let intranetHttpsResourceTimeout: TimeInterval = 10.0
    public static let intranetErrConnect = "无法连接该地址，请检查 IP 和端口"
    public static let intranetErrTimeout = "探测超时，请检查 IP 和端口"
    public static let intranetErrNotWeb = "该地址不是网页服务，无法创建"

    public static func probe(port: Int, scheme: String, wantHttp: Bool,
                             tcpTimeout: TimeInterval = ProbeService.tcpTimeout,
                             httpTimeout: TimeInterval = ProbeService.httpTimeout,
                             httpsRequestTimeout: TimeInterval = ProbeService.httpsRequestTimeout,
                             httpsResourceTimeout: TimeInterval = ProbeService.httpsResourceTimeout) async -> ProbeResult {
        let t0 = Date()
        let tcp = NetUtil.tcpCheck(host: "127.0.0.1", port: port, timeout: tcpTimeout)
        let tcpMs = max(1, Int(Date().timeIntervalSince(t0) * 1000))
        if tcp != .ok {
            var isTimeout = false
            if case .timeout = tcp { isTimeout = true }
            return ProbeResult(alive: false, web: false, scheme: scheme, title: "", status: 0, latencyMs: 0, error: "无法连接本地端口", timedOut: isTimeout, webConclusive: !isTimeout)
        }
        if !wantHttp {
            return ProbeResult(alive: true, web: false, scheme: scheme, title: "", status: 0, latencyMs: tcpMs, error: "")
        }
        if scheme == "https" {
            return await httpsProbe(port: port, tcpMs: tcpMs, requestTimeout: httpsRequestTimeout, resourceTimeout: httpsResourceTimeout)
        }
        let start = Date()
        switch rawHTTP(host: "127.0.0.1", port: port, timeout: httpTimeout) {
        case .response(let raw):
            let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
            let title = extractTitle(raw.body) ?? "网页服务"
            return ProbeResult(alive: true, web: true, scheme: scheme, title: title, status: raw.status, latencyMs: ms, error: "")
        case .timeout:
            return ProbeResult(alive: true, web: false, scheme: scheme, title: "", status: 0, latencyMs: tcpMs, error: "", timedOut: true, webConclusive: false)
        case .invalid, .connectFailed:
            return ProbeResult(alive: true, web: false, scheme: scheme, title: "", status: 0, latencyMs: tcpMs, error: "")
        }
    }

    /// 内网网页探测：直接向 host:port 发起 HTTP(S) 请求（不走 SSH、不走本地转发）
    /// 只有收到合法 HTTP 响应才判定为网页服务。
    public static func probeIntranet(host: String, port: Int,
                                     tcpTimeout: TimeInterval = ProbeService.intranetTcpTimeout,
                                     httpTimeout: TimeInterval = ProbeService.intranetHttpTimeout,
                                     httpsRequestTimeout: TimeInterval = ProbeService.intranetHttpsRequestTimeout,
                                     httpsResourceTimeout: TimeInterval = ProbeService.intranetHttpsResourceTimeout) async -> IntranetProbeResult {
        let tcp = NetUtil.tcpCheck(host: host, port: port, timeout: tcpTimeout)
        switch tcp {
        case .ok:
            break
        case .timeout:
            return IntranetProbeResult(ok: false, error: intranetErrTimeout)
        default:
            return IntranetProbeResult(ok: false, error: intranetErrConnect)
        }
        let httpOutcome = rawHTTP(host: host, port: port, timeout: httpTimeout)
        if case .response(let raw) = httpOutcome {
            let title = extractTitle(raw.body) ?? "网页服务"
            return IntranetProbeResult(ok: true, scheme: "http", title: title, error: "")
        }
        let httpsOutcome = await httpsWebAttempt(host: host, port: port, requestTimeout: httpsRequestTimeout, resourceTimeout: httpsResourceTimeout)
        if case .response(_, let title) = httpsOutcome {
            return IntranetProbeResult(ok: true, scheme: "https", title: title, error: "")
        }
        var httpsNotWeb = false
        var httpsTimeout = false
        switch httpsOutcome {
        case .notWeb: httpsNotWeb = true
        case .timeout: httpsTimeout = true
        case .connectFailed, .response: break
        }
        if isInvalidResponse(httpOutcome) || httpsNotWeb {
            return IntranetProbeResult(ok: false, error: intranetErrNotWeb)
        }
        if isTimeoutOutcome(httpOutcome) || httpsTimeout {
            return IntranetProbeResult(ok: false, error: intranetErrTimeout)
        }
        return IntranetProbeResult(ok: false, error: intranetErrConnect)
    }

    private static func isInvalidResponse(_ o: RawHTTPOutcome) -> Bool {
        if case .invalid = o { return true }
        return false
    }

    private static func isTimeoutOutcome(_ o: RawHTTPOutcome) -> Bool {
        if case .timeout = o { return true }
        return false
    }

    private enum WebAttemptOutcome {
        case response(status: Int, title: String)
        case timeout
        case notWeb
        case connectFailed
    }

    private static func httpsWebAttempt(host: String, port: Int, requestTimeout: TimeInterval,
                                        resourceTimeout: TimeInterval) async -> WebAttemptOutcome {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = requestTimeout
        cfg.timeoutIntervalForResource = resourceTimeout
        cfg.waitsForConnectivity = false
        cfg.connectionProxyDictionary = [:]
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        let delegate = InsecureDelegate()
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let url = URL(string: "https://" + host + ":" + String(port) + "/") else { return .notWeb }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = requestTimeout
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X) DarkMatter/1.2.2", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return .notWeb }
            let body = String(data: data.prefix(256 * 1024), encoding: .utf8) ?? ""
            let title = extractTitle(body) ?? "网页服务"
            return .response(status: http.statusCode, title: title)
        } catch {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain {
                switch ns.code {
                case NSURLErrorTimedOut:
                    return .timeout
                case NSURLErrorCannotParseResponse, NSURLErrorBadServerResponse, NSURLErrorUnsupportedURL,
                     NSURLErrorCannotDecodeRawData, NSURLErrorCannotDecodeContentData:
                    return .notWeb
                default:
                    return .connectFailed
                }
            }
            return .connectFailed
        }
    }

    private static func httpsProbe(port: Int, tcpMs: Int, requestTimeout: TimeInterval, resourceTimeout: TimeInterval) async -> ProbeResult {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = requestTimeout
        cfg.timeoutIntervalForResource = resourceTimeout
        cfg.waitsForConnectivity = false
        cfg.connectionProxyDictionary = [:]
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        let delegate = InsecureDelegate()
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let url = URL(string: "https://127.0.0.1:" + String(port) + "/") else {
            return ProbeResult(alive: true, web: false, scheme: "https", title: "", status: 0, latencyMs: tcpMs, error: "")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = requestTimeout
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X) DarkMatter/1.1", forHTTPHeaderField: "User-Agent")
        let start = Date()
        do {
            let (data, resp) = try await session.data(for: req)
            let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
            guard let http = resp as? HTTPURLResponse else {
                return ProbeResult(alive: true, web: false, scheme: "https", title: "", status: 0, latencyMs: tcpMs, error: "")
            }
            let body = String(data: data.prefix(256 * 1024), encoding: .utf8) ?? ""
            let title = extractTitle(body) ?? "网页服务"
            return ProbeResult(alive: true, web: true, scheme: "https", title: title, status: http.statusCode, latencyMs: ms, error: "")
        } catch {
            let ns = error as NSError
            let timedOut = ns.domain == NSURLErrorDomain && ns.code == NSURLErrorTimedOut
            return ProbeResult(alive: true, web: false, scheme: "https", title: "", status: 0, latencyMs: tcpMs, error: error.localizedDescription, timedOut: timedOut, webConclusive: !timedOut)
        }
    }

    private struct RawResponse {
        let status: Int
        let body: String
    }

    private enum RawHTTPOutcome {
        case response(RawResponse)
        case timeout
        case invalid
        case connectFailed
    }

    private static func rawHTTP(host: String, port: Int, timeout: TimeInterval) -> RawHTTPOutcome {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        let gai = getaddrinfo(host, String(port), &hints, &res)
        if gai != 0 { return .connectFailed }
        defer { freeaddrinfo(res) }
        var lastOutcome: RawHTTPOutcome = .connectFailed
        var ptr = res
        while let ai = ptr {
            let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            if fd >= 0 {
                let flags = fcntl(fd, F_GETFL, 0)
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
                let rc = connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
                var connected = false
                var connectTimedOut = false
                if rc == 0 {
                    connected = true
                } else if errno == EINPROGRESS {
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    let cp = poll(&pfd, 1, Int32(max(1, timeout * 1000)))
                    if cp == 0 {
                        connectTimedOut = true
                    } else if cp > 0 {
                        var soErr: Int32 = 0
                        var len = socklen_t(MemoryLayout<Int32>.size)
                        getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &len)
                        if soErr == 0 { connected = true }
                    }
                }
                if connected {
                    let outcome = exchangeHTTP(fd: fd, host: host, timeout: timeout)
                    close(fd)
                    if case .connectFailed = outcome {
                        lastOutcome = .connectFailed
                    } else {
                        return outcome
                    }
                } else {
                    close(fd)
                    if connectTimedOut { lastOutcome = .timeout }
                }
            }
            ptr = ai.pointee.ai_next
        }
        return lastOutcome
    }

    private static func exchangeHTTP(fd: Int32, host: String, timeout: TimeInterval) -> RawHTTPOutcome {
        let crlf = String(UnicodeScalar(13)!) + String(UnicodeScalar(10)!)
        let req = "GET / HTTP/1.1" + crlf + "Host: " + host + crlf + "User-Agent: DarkMatter/1.2.2" + crlf + "Accept: */*" + crlf + "Connection: close" + crlf + crlf
        let bytes = Array(req.utf8)
        _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress, bytes.count) }
        var data = Data()
        let deadline = Date().addingTimeInterval(timeout)
        var buf = [UInt8](repeating: 0, count: 4096)
        var timedOut = false
        var peerClosed = false
        while data.count < 512 * 1024 {
            let remain = Int32(deadline.timeIntervalSinceNow * 1000)
            if remain <= 0 { timedOut = true; break }
            var rp = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let pr = poll(&rp, 1, max(10, remain))
            if pr == 0 { timedOut = true; break }
            if pr < 0 { break }
            let n = read(fd, &buf, buf.count)
            if n <= 0 { peerClosed = true; break }
            data.append(buf, count: n)
            if let head = String(data: data.prefix(256), encoding: .isoLatin1) {
                if let nl = head.firstIndex(of: Character(UnicodeScalar(10)!)) {
                    let first = String(head[..<nl]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !first.hasPrefix("HTTP/") { return .invalid }
                }
            }
        }
        let sepBytes = Data([13, 10, 13, 10])
        let headerText: String
        let bodyData: Data
        if let r = data.range(of: sepBytes) {
            headerText = String(decoding: data[..<r.lowerBound], as: UTF8.self)
            bodyData = Data(data[r.upperBound...])
        } else {
            headerText = String(decoding: data, as: UTF8.self)
            bodyData = Data()
        }
        let nlChar = Character(UnicodeScalar(10)!)
        let firstLine = String(headerText.prefix(while: { $0 != nlChar })).trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = firstLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0].hasPrefix("HTTP/"), let status = Int(parts[1]) else {
            if timedOut && !peerClosed { return .timeout }
            return .invalid
        }
        var body = ""
        if headerText.lowercased().contains("transfer-encoding: chunked") {
            body = decodeChunkedData(bodyData)
        } else {
            body = String(data: bodyData, encoding: .utf8) ?? String(data: bodyData, encoding: .isoLatin1) ?? ""
        }
        return .response(RawResponse(status: status, body: body))
    }

    private static func decodeChunkedData(_ input: Data) -> String {
        let bytes = [UInt8](input)
        var out: [UInt8] = []
        var i = 0
        while i < bytes.count {
            var j = i
            while j < bytes.count && !(bytes[j] == 13 || bytes[j] == 10) { j += 1 }
            if j >= bytes.count { break }
            let line = String(decoding: bytes[i..<j], as: UTF8.self)
            var sizeStr = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let semi = sizeStr.firstIndex(of: ";") { sizeStr = String(sizeStr[..<semi]) }
            guard let size = Int(sizeStr, radix: 16), size > 0 else { break }
            var k = j
            while k < bytes.count && (bytes[k] == 13 || bytes[k] == 10) { k += 1 }
            let end = min(bytes.count, k + size)
            out.append(contentsOf: bytes[k..<end])
            i = end
            while i < bytes.count && (bytes[i] == 13 || bytes[i] == 10) { i += 1 }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func extractTitle(_ html: String) -> String? {
        guard let s = html.range(of: "<title[^>]*>", options: [.regularExpression, .caseInsensitive]),
              let e = html.range(of: "</title>", options: [.caseInsensitive], range: s.upperBound..<html.endIndex) else {
            return nil
        }
        var t = String(html[s.upperBound..<e.lowerBound])
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "&amp;", with: "&")
        t = t.replacingOccurrences(of: "&lt;", with: "<")
        t = t.replacingOccurrences(of: "&gt;", with: ">")
        if t.isEmpty { return nil }
        if t.count > 80 { t = String(t.prefix(80)) }
        return t
    }
}
