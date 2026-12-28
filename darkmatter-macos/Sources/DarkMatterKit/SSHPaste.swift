import Foundation

// MARK: - 粘贴 ssh -L 命令解析（纯函数，供桥接与单测使用）

public struct SSHPasteCommand: Codable, Equatable {
    public var lp: Int
    public var rp: Int
    public var rhost: String
    public var lan: Bool
    public var targetUser: String?
    public var targetHost: String?
    public var targetPort: Int?
    public var warning: String?

    public init(lp: Int, rp: Int, rhost: String, lan: Bool, targetUser: String? = nil,
                targetHost: String? = nil, targetPort: Int? = nil, warning: String? = nil) {
        self.lp = lp
        self.rp = rp
        self.rhost = rhost
        self.lan = lan
        self.targetUser = targetUser
        self.targetHost = targetHost
        self.targetPort = targetPort
        self.warning = warning
    }
}

public struct SSHPasteResponse: Codable, Equatable {
    public var ok: Bool
    public var error: String?
    public var lp: Int?
    public var rp: Int?
    public var rhost: String?
    public var lan: Bool?
    public var targetUser: String?
    public var targetHost: String?
    public var targetPort: Int?
    public var warning: String?

    public init(ok: Bool, error: String? = nil, lp: Int? = nil, rp: Int? = nil, rhost: String? = nil,
                lan: Bool? = nil, targetUser: String? = nil, targetHost: String? = nil,
                targetPort: Int? = nil, warning: String? = nil) {
        self.ok = ok
        self.error = error
        self.lp = lp
        self.rp = rp
        self.rhost = rhost
        self.lan = lan
        self.targetUser = targetUser
        self.targetHost = targetHost
        self.targetPort = targetPort
        self.warning = warning
    }
}

public enum SSHPasteError: Error, Equatable {
    case message(String)

    public var message: String {
        switch self {
        case .message(let m): return m
        }
    }
}

public enum SSHPaste {
    public static let usageMessage = "请输入 ssh 命令，例如：ssh -L 3306:127.0.0.1:3306 user@host"
    public static let localOnlyMessage = "仅支持本地转发 -L"

    private static func portValue(_ raw: String, label: String) throws -> Int {
        guard !raw.isEmpty, raw.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(raw), n >= 1, n <= 65535 else {
            throw SSHPasteError.message(label + "需在 1 到 65535 之间")
        }
        return n
    }

    public static func parse(_ input: String) -> Result<SSHPasteCommand, SSHPasteError> {
        let tokens = input.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = tokens.first else { return .failure(.message(usageMessage)) }
        let executable = first.split(separator: "/").last.map(String.init) ?? first
        guard executable == "ssh" else { return .failure(.message(usageMessage)) }

        var specs: [String] = []
        var targetToken: String? = nil
        var explicitUser: String? = nil
        var i = 1
        do {
            while i < tokens.count {
                let tok = tokens[i]
                i += 1
                if tok.hasPrefix("-") && tok.count > 1 {
                    if tok == "-L" {
                        guard i < tokens.count else { throw SSHPasteError.message("缺少 -L 转发参数") }
                        specs.append(tokens[i])
                        i += 1
                    } else if tok.hasPrefix("-L") {
                        specs.append(String(tok.dropFirst(2)))
                    } else if tok == "-R" || tok.hasPrefix("-R") || tok == "-D" || tok.hasPrefix("-D") {
                        throw SSHPasteError.message(localOnlyMessage)
                    } else if tok == "-p" {
                        guard i < tokens.count else { throw SSHPasteError.message("缺少 -p 端口参数") }
                        let v = tokens[i]
                        i += 1
                        _ = try portValue(v, label: "SSH 端口")
                    } else if tok == "-l" {
                        guard i < tokens.count else { throw SSHPasteError.message("缺少 -l 用户参数") }
                        explicitUser = tokens[i]
                        i += 1
                    } else if tok == "-i" || tok == "-o" {
                        if i < tokens.count { i += 1 }
                    } else if ["-N", "-f", "-C", "-q", "-v", "-T", "-4", "-6"].contains(tok) {
                        // 无参开关，忽略
                    } else {
                        // 其它未知开关：忽略该 token
                    }
                } else {
                    targetToken = tok
                }
            }
            guard let rawSpec = specs.first else { throw SSHPasteError.message("命令中没有 -L 转发参数") }
            let parsed = try parseForwardSpec(rawSpec)
            let warning = specs.count > 1 ? "检测到多个 -L，已使用第一条" : nil
            var targetUser: String? = explicitUser
            var targetHost: String? = nil
            var targetPort: Int? = nil
            if let t = targetToken {
                var hostPart = t
                if let at = t.lastIndex(of: "@") {
                    targetUser = String(t[..<at])
                    hostPart = String(t[t.index(after: at)...])
                }
                let colons = hostPart.filter { $0 == ":" }.count
                if colons == 1, let colon = hostPart.lastIndex(of: ":") {
                    let portStr = String(hostPart[hostPart.index(after: colon)...])
                    targetPort = try portValue(portStr, label: "端口")
                    hostPart = String(hostPart[..<colon])
                }
                targetHost = hostPart.isEmpty ? nil : hostPart
            }
            return .success(SSHPasteCommand(lp: parsed.lp, rp: parsed.rp, rhost: parsed.rhost, lan: parsed.lan,
                                            targetUser: targetUser, targetHost: targetHost,
                                            targetPort: targetPort, warning: warning))
        } catch let e as SSHPasteError {
            return .failure(e)
        } catch {
            return .failure(.message("解析失败，请检查命令格式"))
        }
    }

    private static func parseForwardSpec(_ raw: String) throws -> (lp: Int, rp: Int, rhost: String, lan: Bool) {
        var bind: String? = nil
        var rest = raw
        if raw.hasPrefix(":::") {
            bind = "::"
            rest = String(raw.dropFirst(3))
        }
        let parts = rest.components(separatedBy: ":")
        let lStr: String
        let rStr: String
        let pStr: String
        if parts.count == 4 {
            if bind == nil { bind = parts[0] }
            lStr = parts[1]; rStr = parts[2]; pStr = parts[3]
        } else if parts.count == 3 {
            lStr = parts[0]; rStr = parts[1]; pStr = parts[2]
        } else {
            throw SSHPasteError.message("无效的 -L 转发格式，应为 [bind:]lport:rhost:rport")
        }
        let lp = try portValue(lStr, label: "本地端口")
        let rp = try portValue(pStr, label: "远程端口")
        let rawHost = rStr.trimmingCharacters(in: .whitespaces)
        var rhost = rawHost
        if rawHost.lowercased() == "localhost" || rawHost == "127.0.0.1" {
            rhost = ""
        } else if !DMValidation.isValidRemoteHost(rawHost) {
            throw SSHPasteError.message("远程主机地址不合法：" + rawHost)
        }
        let lan = bind == "0.0.0.0" || bind == "::" || bind == "*"
        return (lp, rp, rhost, lan)
    }

    public static func response(_ input: String) -> SSHPasteResponse {
        switch parse(input) {
        case .failure(let e):
            return SSHPasteResponse(ok: false, error: e.message)
        case .success(let c):
            return SSHPasteResponse(ok: true, lp: c.lp, rp: c.rp, rhost: c.rhost, lan: c.lan,
                                    targetUser: c.targetUser, targetHost: c.targetHost,
                                    targetPort: c.targetPort, warning: c.warning)
        }
    }
}

// MARK: - nettop 流量采样输出解析

public struct TrafficBytes: Equatable {
    public var sent: Int64
    public var read: Int64

    public init(sent: Int64, read: Int64) {
        self.sent = sent
        self.read = read
    }
}

public enum TrafficSample {
    /// 解析 `nettop -P -x -l 1 -J bytes_in,bytes_out -p <pid>` 输出：表头 "bytes_in bytes_out"，
    /// 数据行 "<Name>.<pid> <bytes_in> <bytes_out>"。bytes_in 为接收，bytes_out 为发送。
    public static func parseNettop(_ output: String, pid: Int32) -> TrafficBytes? {
        let suffix = "." + String(pid)
        for line in output.split(whereSeparator: { $0.isNewline }) {
            let cols = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard cols.count >= 3 else { continue }
            let n = cols.count
            guard let bytesIn = Int64(cols[n - 2]), let bytesOut = Int64(cols[n - 1]) else { continue }
            guard cols[0].hasSuffix(suffix) || cols[n - 3].hasSuffix(suffix) else { continue }
            return TrafficBytes(sent: bytesOut, read: bytesIn)
        }
        return nil
    }
}
