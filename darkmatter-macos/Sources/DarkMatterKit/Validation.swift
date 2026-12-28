import Foundation

public enum DMValidation {
    public static let webPorts: [Int] = [80, 443, 3000, 5000, 8000, 8080, 8443, 8888, 9000, 9090]
    public static let hbOptions: [Int] = [10, 30, 60]

    public static func parsePort(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        guard let n = Int(s), n >= 1, n <= 65535 else { return nil }
        return n
    }

    public static func effectiveRemoteHost(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "127.0.0.1" : s
    }

    public static func isValidRemoteHost(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return true }
        if s.count > 253 { return false }
        var v4 = in_addr()
        if inet_pton(AF_INET, s, &v4) == 1 { return true }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, s, &v6) == 1 { return true }
        let labels = s.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        var allNumeric = true
        for label in labels {
            if label.isEmpty || label.count > 63 { return false }
            if label.first == "-" || label.last == "-" { return false }
            for ch in label {
                if !(ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-")) { return false }
            }
            if !(label.allSatisfy({ $0.isASCII && $0.isNumber })) { allNumeric = false }
        }
        if allNumeric { return false }
        return true
    }

    public static func isWebPort(_ p: Int) -> Bool { webPorts.contains(p) }
    public static func defaultScheme(_ p: Int) -> String { (p == 443 || p == 8443) ? "https" : "http" }

    public static func backoffFor(_ attempts: Int) -> Int {
        let arr = [2, 4, 8]
        let idx = min(max(attempts - 1, 0), arr.count - 1)
        return arr[idx]
    }

    public static func newId(_ prefix: String) -> String {
        let t = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
        let r = String(Int.random(in: 100...999), radix: 36)
        return prefix + t + r
    }

    public static func todayString() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    public static func formatDuration(_ seconds: Int) -> String {
        let m = seconds / 60
        if m < 60 { return "\(m) 分 \(seconds % 60) 秒" }
        return "\(m / 60) 小时 \(m % 60) 分"
    }

    public static func formatFingerprint(_ fp: String) -> String {
        let raw = fp.hasPrefix("SHA256:") ? String(fp.dropFirst(7)) : fp
        var out = ""
        var i = raw.startIndex
        var n = 0
        while i < raw.endIndex {
            let j = raw.index(i, offsetBy: 4, limitedBy: raw.endIndex) ?? raw.endIndex
            if n > 0 { out += " " }
            out += raw[i..<j]
            n += 1
            i = j
        }
        return out
    }

    /// 空闲自动释放分钟数归一化：0 = 一直不释放；仅接受 1...1440，非法回 0（保持旧行为）
    public static func normalizeIdleMinutes(_ raw: Int) -> Int {
        if raw <= 0 { return 0 }
        if raw > 1440 { return 0 }
        return raw
    }

    /// 当前本地时间 HH:mm:ss，用于事件记录
    public static func clockTime(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }
}
