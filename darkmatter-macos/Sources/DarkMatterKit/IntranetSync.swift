import Foundation
import Darwin
import CryptoKit

/// 同步扫描得到的一条 SSH 主机密钥（来自 ssh-keyscan 输出）
public struct KeyscanEntry: Equatable {
    public let ip: String
    public let port: Int
    public let keyType: String
    public let keyData: String

    public init(ip: String, port: Int, keyType: String, keyData: String) {
        self.ip = ip
        self.port = port
        self.keyType = keyType
        self.keyData = keyData
    }
}

/// 已计算指纹的发现结果
public struct IntranetFoundKey: Equatable {
    public let ip: String
    public let port: Int
    public let keyType: String
    public let keyData: String
    public let fingerprint: String

    public init(ip: String, port: Int, keyType: String, keyData: String, fingerprint: String) {
        self.ip = ip
        self.port = port
        self.keyType = keyType
        self.keyData = keyData
        self.fingerprint = fingerprint
    }
}

/// 匹配项 {hostId, hostName, ip}
public struct IntranetMatch: Codable, Equatable {
    public var hostId: String
    public var hostName: String
    public var ip: String

    public init(hostId: String, hostName: String, ip: String) {
        self.hostId = hostId
        self.hostName = hostName
        self.ip = ip
    }
}

/// 一次同步中要探测/upsert 的目标（本轮已按 targetHost.lower + ':' + targetPort 去重）
public struct IntranetSyncRequest: Equatable {
    public var hostId: String
    public var hostName: String
    public var tunnelId: String
    public var fallbackTitle: String
    public var targetHost: String
    public var targetPort: Int

    public init(hostId: String, hostName: String, tunnelId: String, fallbackTitle: String,
                targetHost: String, targetPort: Int) {
        self.hostId = hostId
        self.hostName = hostName
        self.tunnelId = tunnelId
        self.fallbackTitle = fallbackTitle
        self.targetHost = targetHost
        self.targetPort = targetPort
    }
}

/// 直连探测成功后的结果
public struct IntranetSyncProbe: Equatable {
    public var scheme: String
    public var title: String

    public init(scheme: String, title: String) {
        self.scheme = scheme
        self.title = title
    }
}

public struct IntranetUpsertOutcome: Equatable {
    public var services: [IntranetService]
    public var added: Int
    public var updated: Int

    public init(services: [IntranetService], added: Int, updated: Int) {
        self.services = services
        self.added = added
        self.updated = updated
    }
}

public struct IntranetSyncApplyResult: Equatable {
    public var services: [IntranetService]
    public var added: Int
    public var updated: Int

    public init(services: [IntranetService], added: Int, updated: Int) {
        self.services = services
        self.added = added
        self.updated = updated
    }
}

/// 每个匹配主机对应的服务展示名（结果面板可另列）
public struct IntranetSyncHostServices: Codable, Equatable {
    public var hostId: String
    public var ip: String
    public var names: [String]

    public init(hostId: String, ip: String, names: [String]) {
        self.hostId = hostId
        self.ip = ip
        self.names = names
    }
}

public struct IntranetSyncResult: Codable, Equatable {
    public var ok: Bool
    public var error: String?
    public var matched: [IntranetMatch]
    public var added: Int
    public var updated: Int
    public var summary: String
    public var servicesByHost: [IntranetSyncHostServices]
    public var discovered: Int

    public init(ok: Bool, error: String? = nil, matched: [IntranetMatch] = [], added: Int = 0,
                updated: Int = 0, summary: String = "", servicesByHost: [IntranetSyncHostServices] = [],
                discovered: Int = 0) {
        self.ok = ok
        self.error = error
        self.matched = matched
        self.added = added
        self.updated = updated
        self.summary = summary
        self.servicesByHost = servicesByHost
        self.discovered = discovered
    }
}

public struct IntranetKeyscanBatch: Equatable {
    public let port: Int
    public let ips: [String]

    public init(port: Int, ips: [String]) {
        self.port = port
        self.ips = ips
    }
}

/// 内网网页服务同步：纯逻辑部分 + 只读 ssh-keyscan 扫描（不认证、不写 known_hosts/信任状态）
public enum IntranetSync {
    // 统一文案
    public static let noTrustedMessage = "没有已信任指纹的主机，请先连接一次主机确认指纹"
    public static let noSubnetMessage = "未找到可扫描的内网网段"
    public static let noMatchMessage = "未发现与已保存主机指纹一致的内网设备"
    public static let keyscanMissingMessage = "无法启动系统 ssh-keyscan，请检查系统工具"
    public static let busyMessage = "内网同步正在进行中，请稍候…"
    public static let scanningText = "正在扫描内网网段…"

    // 上限与超时
    public static let maxSSHPorts = 16
    public static let maxSubnets = 8
    public static let keyscanExecutable = "/usr/bin/ssh-keyscan"
    public static let keyscanConnectTimeoutSeconds = 1
    // 每批 128 个目标：单进程并发不超过 GUI 应用常见的 256 fd 软限制
    public static let keyscanBatchSize = 128
    // One ssh-keyscan process per target: a batched -f list aborts the whole batch when
    // any address returns EHOSTUNREACH/ENETUNREACH ("No route / Host is down"), silently
    // skipping later hosts in the list. Per-target calls keep concurrency bounded and
    // isolate failures; 16 processes stay well under the GUI fd limit.
    public static let keyscanMaxConcurrent = 16
    public static let keyscanProcessTimeout: TimeInterval = 20
    public static let probeMaxConcurrent = 8

    public static func summary(matched: Int, added: Int, updated: Int) -> String {
        return "发现 \(matched) 台匹配主机 · 新增 \(added) 个网页服务 · 更新 \(updated) 个网页服务"
    }

    // MARK: - IPv4 / 网段推导

    public static func ipv4Octets(_ s: String) -> [Int]? {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 3, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p), n >= 0, n <= 255 else { return nil }
            out.append(n)
        }
        return out
    }

    public static func isIPv4(_ s: String) -> Bool {
        return ipv4Octets(s) != nil
    }

    /// 排除 127/8、169.254/16、0/8、组播/广播/保留地址，以及 /24 的网络地址/广播地址
    public static func isScannableIPv4(_ ip: String) -> Bool {
        guard let o = ipv4Octets(ip) else { return false }
        if o[0] == 0 { return false }
        if o[0] == 127 { return false }
        if o[0] == 169 && o[1] == 254 { return false }
        if o[0] >= 224 { return false }
        if o[3] == 0 || o[3] == 255 { return false }
        return true
    }

    /// 所在 /24（a.b.c.0/24）；不可扫描的地址返回 nil
    public static func subnet24(forIPv4 ip: String) -> String? {
        guard isScannableIPv4(ip), let o = ipv4Octets(ip) else { return nil }
        return "\(o[0]).\(o[1]).\(o[2]).0/24"
    }

    /// 从本机 IPv4 列表推导可扫描网段：过滤、去重、按字符串排序、最多取 limit(8) 个
    public static func scanSubnets(fromIPv4s ips: [String], limit: Int = IntranetSync.maxSubnets) -> [String] {
        var set = Set<String>()
        for ip in ips {
            if let sn = subnet24(forIPv4: ip) { set.insert(sn) }
        }
        return Array(set.sorted().prefix(max(0, limit)))
    }

    /// 本机所有 UP、非回环 IPv4 网卡地址（getifaddrs）
    public static func localIPv4Addresses() -> [String] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var out: [String] = []
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            p = cur.pointee.ifa_next
            let flags = Int32(cur.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let addr = cur.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                out.append(String(cString: host))
            }
        }
        return out
    }

    public static func localScanSubnets() -> [String] {
        return scanSubnets(fromIPv4s: localIPv4Addresses())
    }

    /// 每个 /24 生成 a.b.c.1–254（按网段顺序、段内升序）；includeIPs 中落在选中网段的地址也会补齐
    public static func targetsForSubnets(_ subnets: [String], includeIPs: [String] = []) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        var selectedPrefixes = Set<String>()
        for sn in subnets {
            guard sn.hasSuffix("/24") else { continue }
            let base = String(sn.dropLast(3))
            guard let o = ipv4Octets(base), o[3] == 0 else { continue }
            selectedPrefixes.insert("\(o[0]).\(o[1]).\(o[2]).0/24")
            for i in 1...254 {
                let ip = "\(o[0]).\(o[1]).\(o[2]).\(i)"
                if seen.insert(ip).inserted { out.append(ip) }
            }
        }
        for ip in includeIPs {
            guard isScannableIPv4(ip), let o = ipv4Octets(ip) else { continue }
            let prefix = "\(o[0]).\(o[1]).\(o[2]).0/24"
            guard selectedPrefixes.contains(prefix) else { continue }
            if seen.insert(ip).inserted { out.append(ip) }
        }
        return out
    }

    // MARK: - 已保存主机 / SSH 端口

    /// 已保存主机中 hostKeyFingerprint（trim 后）非空的主机，保持原顺序
    public static func trustedHosts(_ hosts: [Host]) -> [Host] {
        return hosts.filter { !(($0.hostKeyFingerprint ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).isEmpty }
    }

    /// SSH 端口集合：固定包含标准端口 22，再并入已信任主机的 port（去重、有效 1..65535），最多 limit(16) 个
    public static func sshPorts(for hosts: [Host], limit: Int = IntranetSync.maxSSHPorts) -> [Int] {
        var out: [Int] = []
        var seen = Set<Int>()
        if limit > 0 {
            out.append(22)
            seen.insert(22)
        }
        for h in trustedHosts(hosts) {
            if out.count >= limit { break }
            let p = h.port
            guard p >= 1, p <= 65535, !seen.contains(p) else { continue }
            seen.insert(p)
            out.append(p)
        }
        return out
    }

    // MARK: - ssh-keyscan 输出解析 / 指纹

    /// 解析 ssh-keyscan 的 host token：支持 `[ip]:port` 与裸 `ip`（也兼容裸 `ip:port`）
    public static func parseHostToken(_ token: String, defaultPort: Int = 22) -> (host: String, port: Int)? {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("[") {
            guard let close = t.firstIndex(of: "]") else { return nil }
            let inner = String(t[t.index(after: t.startIndex)..<close])
            guard isIPv4(inner) else { return nil }
            let rest = t[t.index(after: close)...]
            if rest.hasPrefix(":") {
                guard let p = Int(rest.dropFirst()), p >= 1, p <= 65535 else { return nil }
                return (inner, p)
            }
            return (inner, defaultPort)
        }
        if let colon = t.firstIndex(of: ":") {
            let host = String(t[..<colon])
            let portStr = String(t[t.index(after: colon)...])
            guard isIPv4(host), let p = Int(portStr), p >= 1, p <= 65535 else { return nil }
            return (host, p)
        }
        guard isIPv4(t) else { return nil }
        return (t, defaultPort)
    }

    /// 解析 ssh-keyscan 标准输出（跳过空行与 # 注释；只接受 IPv4 host token）
    public static func parseKeyscanOutput(_ text: String, defaultPort: Int = 22) -> [KeyscanEntry] {
        var out: [KeyscanEntry] = []
        for rawLine in text.split(whereSeparator: { $0.isNewline }) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 3 else { continue }
            guard let (ip, port) = parseHostToken(parts[0], defaultPort: defaultPort), isIPv4(ip) else { continue }
            let keyType = parts[1]
            let keyData = parts[2]
            if keyType.isEmpty || keyData.isEmpty { continue }
            out.append(KeyscanEntry(ip: ip, port: port, keyType: keyType, keyData: keyData))
        }
        return out
    }

    /// SHA256: + Base64(SHA256(raw blob)) 去 '=' 填充（与已保存 hostKeyFingerprint 完全一致）
    public static func fingerprint(keyDataBase64: String) -> String? {
        return NetUtil.sha256Fingerprint(keyDataBase64: keyDataBase64)
    }

    public static func fingerprints(from entries: [KeyscanEntry]) -> [IntranetFoundKey] {
        var seen = Set<String>()
        var out: [IntranetFoundKey] = []
        for e in entries {
            guard let fp = fingerprint(keyDataBase64: e.keyData) else { continue }
            let dedupeKey = e.ip + "|" + fp
            if seen.contains(dedupeKey) { continue }
            seen.insert(dedupeKey)
            out.append(IntranetFoundKey(ip: e.ip, port: e.port, keyType: e.keyType, keyData: e.keyData, fingerprint: fp))
        }
        return out
    }

    // MARK: - 匹配

    public static func compareIPv4(_ a: String, _ b: String) -> Int {
        guard let oa = ipv4Octets(a), let ob = ipv4Octets(b) else {
            return a < b ? -1 : (a > b ? 1 : 0)
        }
        for i in 0..<4 {
            if oa[i] != ob[i] { return oa[i] < ob[i] ? -1 : 1 }
        }
        return 0
    }

    /// 按已保存主机顺序匹配；同一主机多个 IP 取数值最小 IP
    public static func matchHosts(hosts: [Host], found: [IntranetFoundKey]) -> [IntranetMatch] {
        var ipByFp: [String: String] = [:]
        for f in found {
            if let cur = ipByFp[f.fingerprint] {
                if compareIPv4(f.ip, cur) < 0 { ipByFp[f.fingerprint] = f.ip }
            } else {
                ipByFp[f.fingerprint] = f.ip
            }
        }
        var out: [IntranetMatch] = []
        for h in hosts {
            let fp = (h.hostKeyFingerprint ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fp.isEmpty, let ip = ipByFp[fp] else { continue }
            out.append(IntranetMatch(hostId: h.id, hostName: h.name, ip: ip))
        }
        return out
    }

    // MARK: - 目标解析 / 本轮去重

    /// rhost = trim(T.rhost)：空 / 127.0.0.1 / localhost（不区分大小写）/ 等于 H.addr（不区分大小写）-> 发现 IP X，否则 rhost
    public static func resolveTargetHost(tunnel: Tunnel, host: Host, matchedIP: String) -> String {
        let rh = tunnel.rhost.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = rh.lowercased()
        let hostAddr = host.addr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if low.isEmpty || low == "127.0.0.1" || low == "localhost" || low == hostAddr { return matchedIP }
        return rh
    }

    /// 对每个匹配主机按现有顺序遍历其 tunnels，生成本轮去重后的探测请求
    public static func planRequests(hosts: [Host], tunnels: [Tunnel], matches: [IntranetMatch]) -> [IntranetSyncRequest] {
        var out: [IntranetSyncRequest] = []
        var seen = Set<String>()
        for m in matches {
            guard let h = hosts.first(where: { $0.id == m.hostId }) else { continue }
            for t in tunnels where t.hostId == h.id {
                let targetHost = resolveTargetHost(tunnel: t, host: h, matchedIP: m.ip)
                let targetPort = t.rp
                guard targetPort >= 1, targetPort <= 65535 else { continue }
                let dedupeKey = targetHost.lowercased() + ":" + String(targetPort)
                if seen.contains(dedupeKey) { continue }
                seen.insert(dedupeKey)
                out.append(IntranetSyncRequest(hostId: h.id, hostName: h.name, tunnelId: t.id,
                                               fallbackTitle: t.web?.title ?? "",
                                               targetHost: targetHost, targetPort: targetPort))
            }
        }
        return out
    }

    // MARK: - upsert

    /// 探测成功后的单条 upsert：1) sourceTunnelId 原地更新 2) 同 host(不区分大小写)+port 采纳 3) 新增；永不修改已有 name
    public static func upsert(existing: [IntranetService], request: IntranetSyncRequest,
                              probe: IntranetSyncProbe, newId: () -> String) -> IntranetUpsertOutcome {
        var services = existing
        let probeTitle = probe.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleToUse = !probeTitle.isEmpty ? probe.title : request.fallbackTitle
        let scheme = probe.scheme == "https" ? "https" : "http"

        // 1) sourceTunnelId 命中：原地更新（IP/端口可能变化）
        if let idx = services.firstIndex(where: { !request.tunnelId.isEmpty && $0.sourceTunnelId == request.tunnelId }) {
            let before = services[idx]
            var cur = before
            cur.host = request.targetHost
            cur.port = request.targetPort
            cur.scheme = scheme
            cur.title = titleToUse
            cur.sourceHostId = request.hostId
            // name 与 sourceTunnelId 保持不动
            services[idx] = cur
            return IntranetUpsertOutcome(services: services, added: 0, updated: cur != before ? 1 : 0)
        }

        // 2) 同 host（不区分大小写）+ port 命中：采纳，写入来源与 scheme/title（name 不动）
        if let idx = services.firstIndex(where: {
            $0.host.lowercased() == request.targetHost.lowercased() && $0.port == request.targetPort
        }) {
            let before = services[idx]
            var cur = before
            cur.sourceHostId = request.hostId
            cur.sourceTunnelId = request.tunnelId
            cur.scheme = scheme
            cur.title = titleToUse
            services[idx] = cur
            return IntranetUpsertOutcome(services: services, added: 0, updated: cur != before ? 1 : 0)
        }

        // 3) 新增（name 为空串，网页标题只进 title）
        let item = IntranetService(id: newId(), host: request.targetHost, port: request.targetPort,
                                   scheme: scheme, title: titleToUse, name: "",
                                   sourceHostId: request.hostId, sourceTunnelId: request.tunnelId)
        services.append(item)
        return IntranetUpsertOutcome(services: services, added: 1, updated: 0)
    }

    /// 按请求顺序应用探测结果（nil = 探测失败 -> 跳过）；未出现在请求中的已有条目原样保留
    public static func apply(existing: [IntranetService], requests: [IntranetSyncRequest],
                             probes: [IntranetSyncProbe?],
                             idGenerator: () -> String = { DMValidation.newId("i") }) -> IntranetSyncApplyResult {
        var services = existing
        var added = 0
        var updated = 0
        for (i, req) in requests.enumerated() {
            guard i < probes.count, let p = probes[i] else { continue }
            let r = upsert(existing: services, request: req, probe: p, newId: idGenerator)
            services = r.services
            added += r.added
            updated += r.updated
        }
        return IntranetSyncApplyResult(services: services, added: added, updated: updated)
    }

    // MARK: - 展示名规则

    /// 内网服务展示名：trim(name) -> 来源隧道名 -> trim(title) -> host:port
    public static func intranetDisplayName(_ service: IntranetService, tunnels: [Tunnel]) -> String {
        let name = service.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        if !service.sourceTunnelId.isEmpty, let tunnel = tunnels.first(where: { $0.id == service.sourceTunnelId }) {
            let tn = tunnel.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tn.isEmpty { return tn }
        }
        let title = service.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        return service.host + ":" + String(service.port)
    }

    /// 隧道展示名（基本名）：trim(tunnel.name) -> trim(web.title) -> ""（空串表示沿用各位置原有默认显示）
    public static func tunnelDisplayName(_ tunnel: Tunnel) -> String {
        let name = tunnel.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        if let web = tunnel.web {
            let wt = web.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !wt.isEmpty { return wt }
        }
        return ""
    }

    public static func displayNames(forHostId hostId: String, services: [IntranetService], tunnels: [Tunnel]) -> [String] {
        var out: [String] = []
        for s in services where s.sourceHostId == hostId {
            let n = intranetDisplayName(s, tunnels: tunnels)
            if !out.contains(n) { out.append(n) }
        }
        return out
    }

    // MARK: - ssh-keyscan 批量扫描（只读握手，不认证、不写 known_hosts）

    public static var canRunKeyscan: Bool {
        return FileManager.default.isExecutableFile(atPath: keyscanExecutable)
    }

    /// 按端口把 IP 列表切成批次（每个 ssh-keyscan 进程最多 batchSize 个目标）
    public static func keyscanBatches(ips: [String], ports: [Int], batchSize: Int = IntranetSync.keyscanBatchSize) -> [IntranetKeyscanBatch] {
        guard batchSize > 0, !ips.isEmpty, !ports.isEmpty else { return [] }
        var out: [IntranetKeyscanBatch] = []
        for port in ports {
            var i = 0
            while i < ips.count {
                let j = min(ips.count, i + batchSize)
                out.append(IntranetKeyscanBatch(port: port, ips: Array(ips[i..<j])))
                i = j
            }
        }
        return out
    }

    /// 对每个 IP × 每个 SSH 端口做只读握手，解析并计算主机密钥指纹；失败的忽略。并发受控。
    public static func scanHostKeys(ips: [String], ports: [Int],
                                    batchSize: Int = IntranetSync.keyscanBatchSize,
                                    maxConcurrent: Int = IntranetSync.keyscanMaxConcurrent) async -> [IntranetFoundKey] {
        guard !ips.isEmpty, !ports.isEmpty, canRunKeyscan else { return [] }
        var targets: [(ip: String, port: Int)] = []
        for port in ports {
            for ip in ips {
                targets.append((ip: ip, port: port))
            }
        }
        guard !targets.isEmpty else { return [] }
        var out: [IntranetFoundKey] = []
        await withTaskGroup(of: [IntranetFoundKey].self) { group in
            var next = 0
            let limit = max(1, min(maxConcurrent, targets.count))
            for _ in 0..<limit {
                let t = targets[next]
                next += 1
                group.addTask { await runKeyscanHost(ip: t.ip, port: t.port) }
            }
            while let hits = await group.next() {
                out.append(contentsOf: hits)
                if next < targets.count {
                    let t = targets[next]
                    next += 1
                    group.addTask { await runKeyscanHost(ip: t.ip, port: t.port) }
                }
            }
        }
        return out
    }

    private static func runKeyscanHost(ip: String, port: Int) async -> [IntranetFoundKey] {
        let r = await ProcessRunner.run(executable: keyscanExecutable,
                                        args: ["-T", String(keyscanConnectTimeoutSeconds), "-p", String(port), ip],
                                        timeout: keyscanProcessTimeout)
        guard !r.stdout.isEmpty else { return [] }
        let entries = parseKeyscanOutput(r.stdout, defaultPort: port)
        return fingerprints(from: entries)
    }
}

// MARK: - AppCore 同步流程

extension AppCore {
    /// 同步网页服务：扫描本机所在 /24 网段，按已保存主机指纹匹配设备，探测并创建/更新内网网页服务。
    /// 不认证、不写 known_hosts、不修改 hosts/tunnels 配置、不删除未扫到的条目、永不修改已有 name。
    public func syncIntranet() async {
        // 已有同步在跑：立即回一条可辨识的事件，避免前端已置 running 时永久停在「正在扫描」态
        // （例如 WebView 重载后前端状态被清空、又点了同步）。
        if intranetSyncing {
            onEvent?(.intranetSync(IntranetSyncResult(ok: false, error: IntranetSync.busyMessage)))
            return
        }
        intranetSyncing = true
        defer { intranetSyncing = false }

        guard !IntranetSync.trustedHosts(hosts).isEmpty else {
            onEvent?(.intranetSync(IntranetSyncResult(ok: false, error: IntranetSync.noTrustedMessage)))
            return
        }
        let ports = IntranetSync.sshPorts(for: hosts)
        let localIPs = IntranetSync.localIPv4Addresses()
        let subnets = IntranetSync.scanSubnets(fromIPv4s: localIPs)
        guard !subnets.isEmpty else {
            onEvent?(.intranetSync(IntranetSyncResult(ok: false, error: IntranetSync.noSubnetMessage)))
            return
        }
        guard IntranetSync.canRunKeyscan else {
            onEvent?(.intranetSync(IntranetSyncResult(ok: false, error: IntranetSync.keyscanMissingMessage)))
            return
        }
        let targets = IntranetSync.targetsForSubnets(subnets, includeIPs: localIPs)
        let found = await IntranetSync.scanHostKeys(ips: targets, ports: ports)
        let matches = IntranetSync.matchHosts(hosts: hosts, found: found)
        guard !matches.isEmpty else {
            onEvent?(.intranetSync(IntranetSyncResult(ok: true, error: nil,
                                                      summary: IntranetSync.summary(matched: 0, added: 0, updated: 0),
                                                      discovered: 0)))
            return
        }
        let requests = IntranetSync.planRequests(hosts: hosts, tunnels: tunnels, matches: matches)
        let probes = await AppCore.probeSyncRequests(requests)
        let discovered = probes.reduce(0) { $0 + ($1 == nil ? 0 : 1) }
        let applied = IntranetSync.apply(existing: intranet, requests: requests, probes: probes)
        intranet = applied.services
        if applied.added > 0 || applied.updated > 0 {
            persist()
            emitState()
        }
        let byHost = matches.map { m in
            IntranetSyncHostServices(hostId: m.hostId, ip: m.ip,
                                     names: IntranetSync.displayNames(forHostId: m.hostId, services: intranet, tunnels: tunnels))
        }
        let result = IntranetSyncResult(ok: true, error: nil, matched: matches,
                                        added: applied.added, updated: applied.updated,
                                        summary: IntranetSync.summary(matched: matches.count, added: applied.added, updated: applied.updated),
                                        servicesByHost: byHost, discovered: discovered)
        onEvent?(.intranetSync(result))
    }

    /// 对去重后的目标做直连探测（复用 ProbeService.probeIntranet 判定规则），并发有界（8），保持请求顺序。
    private static func probeSyncRequests(_ requests: [IntranetSyncRequest]) async -> [IntranetSyncProbe?] {
        guard !requests.isEmpty else { return [] }
        var probes = [IntranetSyncProbe?](repeating: nil, count: requests.count)
        let limit = max(1, min(IntranetSync.probeMaxConcurrent, requests.count))
        await withTaskGroup(of: (Int, IntranetSyncProbe?).self) { group in
            var next = 0
            for _ in 0..<limit {
                let idx = next
                next += 1
                let req = requests[idx]
                group.addTask {
                    let res = await ProbeService.probeIntranet(host: req.targetHost, port: req.targetPort)
                    if res.ok { return (idx, IntranetSyncProbe(scheme: res.scheme, title: res.title)) }
                    return (idx, nil)
                }
            }
            while let (idx, p) = await group.next() {
                probes[idx] = p
                if next < requests.count {
                    let idx2 = next
                    next += 1
                    let req = requests[idx2]
                    group.addTask {
                        let res = await ProbeService.probeIntranet(host: req.targetHost, port: req.targetPort)
                        if res.ok { return (idx2, IntranetSyncProbe(scheme: res.scheme, title: res.title)) }
                        return (idx2, nil)
                    }
                }
            }
        }
        return probes
    }
}
