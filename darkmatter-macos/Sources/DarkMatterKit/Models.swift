import Foundation

public struct WebInfo: Codable, Equatable {
    public var title: String
    public var scheme: String
    public var status: Int

    public init(title: String, scheme: String, status: Int) {
        self.title = title
        self.scheme = scheme
        self.status = status
    }
}

public struct Host: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var addr: String
    public var port: Int
    public var user: String
    public var auth: String
    public var keyId: String
    public var hostKeyFingerprint: String?
    public var hostKeyType: String?
    public var hostKeyData: String?
    public var up: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, addr, port, user, auth, keyId
        case hostKeyFingerprint, hostKeyType, hostKeyData, up
    }

    public init(id: String, name: String, addr: String, port: Int, user: String,
                auth: String = "password", keyId: String = "",
                hostKeyFingerprint: String? = nil, hostKeyType: String? = nil,
                hostKeyData: String? = nil, up: Bool = false) {
        self.id = id
        self.name = name
        self.addr = addr
        self.port = port
        self.user = user
        self.auth = auth
        self.keyId = keyId
        self.hostKeyFingerprint = hostKeyFingerprint
        self.hostKeyType = hostKeyType
        self.hostKeyData = hostKeyData
        self.up = up
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? DMValidation.newId("h")
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        addr = try c.decodeIfPresent(String.self, forKey: .addr) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 22
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? ""
        auth = try c.decodeIfPresent(String.self, forKey: .auth) ?? "password"
        keyId = try c.decodeIfPresent(String.self, forKey: .keyId) ?? ""
        hostKeyFingerprint = try c.decodeIfPresent(String.self, forKey: .hostKeyFingerprint)
        hostKeyType = try c.decodeIfPresent(String.self, forKey: .hostKeyType)
        hostKeyData = try c.decodeIfPresent(String.self, forKey: .hostKeyData)
        up = false
    }
}

public struct Tunnel: Codable, Equatable, Identifiable {
    public var id: String
    public var hostId: String
    public var name: String
    public var rp: Int
    public var lp: Int
    public var rhost: String
    public var lan: Bool
    public var retryEnabled: Bool
    public var status: String
    public var probe: String
    public var web: WebInfo?
    public var ms: Int
    public var hb: Int
    public var uptime: Int
    public var retries: Int
    public var retryIn: Int
    public var reconnected: Int
    public var lastUp: Bool
    public var lastError: String?

    enum CodingKeys: String, CodingKey {
        case id, hostId, name, rp, lp, rhost, lan, retryEnabled, status, probe, web
        case ms, hb, uptime, retries, retryIn, reconnected, lastUp, lastError
    }

    public init(id: String, hostId: String, rp: Int, lp: Int, rhost: String = "",
                lan: Bool = false, retryEnabled: Bool = true, name: String = "") {
        self.id = id
        self.hostId = hostId
        self.name = name
        self.rp = rp
        self.lp = lp
        self.rhost = rhost
        self.lan = lan
        self.retryEnabled = retryEnabled
        self.status = "off"
        self.probe = "pending"
        self.web = nil
        self.ms = 0
        self.hb = 0
        self.uptime = 0
        self.retries = 0
        self.retryIn = 0
        self.reconnected = 0
        self.lastUp = false
        self.lastError = nil
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? DMValidation.newId("t")
        hostId = try c.decodeIfPresent(String.self, forKey: .hostId) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        rp = try c.decodeIfPresent(Int.self, forKey: .rp) ?? 0
        lp = try c.decodeIfPresent(Int.self, forKey: .lp) ?? 0
        rhost = try c.decodeIfPresent(String.self, forKey: .rhost) ?? ""
        lan = try c.decodeIfPresent(Bool.self, forKey: .lan) ?? false
        retryEnabled = try c.decodeIfPresent(Bool.self, forKey: .retryEnabled) ?? true
        status = "off"
        probe = "pending"
        web = nil
        ms = 0
        hb = 0
        uptime = 0
        retries = 0
        retryIn = 0
        reconnected = 0
        lastUp = try c.decodeIfPresent(Bool.self, forKey: .lastUp) ?? false
        lastError = nil
    }
}

public struct KeyInfo: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var bits: Int
    public var origin: String
    public var date: String
    public var fingerprint: String
    public var publicKey: String
    public var path: String? = nil

    public init(id: String, name: String, bits: Int, origin: String, date: String,
                fingerprint: String, publicKey: String, path: String? = nil) {
        self.id = id
        self.name = name
        self.bits = bits
        self.origin = origin
        self.date = date
        self.fingerprint = fingerprint
        self.publicKey = publicKey
        self.path = path
    }
}

public struct Settings: Codable, Equatable {
    public var themeMode: String
    public var hbSeconds: Int
    public var defaultLan: Bool
    public var autoReconnect: Bool
    /// 空闲自动释放会话：0 = 一直不释放；1...1440 = 分钟数
    public var idleMinutes: Int
    /// 内网模式：开启后侧边栏显示固定主机「内网」
    public var intranetEnabled: Bool

    public init(themeMode: String = "system", hbSeconds: Int = 10,
                defaultLan: Bool = false, autoReconnect: Bool = true, idleMinutes: Int = 0,
                intranetEnabled: Bool = false) {
        self.themeMode = themeMode
        self.hbSeconds = hbSeconds
        self.defaultLan = defaultLan
        self.autoReconnect = autoReconnect
        self.idleMinutes = DMValidation.normalizeIdleMinutes(idleMinutes)
        self.intranetEnabled = intranetEnabled
    }

    enum CodingKeys: String, CodingKey { case themeMode, hbSeconds, defaultLan, autoReconnect, idleMinutes, intranetEnabled }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let t = try c.decodeIfPresent(String.self, forKey: .themeMode) ?? "system"
        themeMode = ["system", "light", "dark"].contains(t) ? t : "system"
        let h = try c.decodeIfPresent(Int.self, forKey: .hbSeconds) ?? 10
        hbSeconds = [10, 30, 60].contains(h) ? h : 10
        defaultLan = try c.decodeIfPresent(Bool.self, forKey: .defaultLan) ?? false
        autoReconnect = try c.decodeIfPresent(Bool.self, forKey: .autoReconnect) ?? true
        let idle = try c.decodeIfPresent(Int.self, forKey: .idleMinutes) ?? 0
        idleMinutes = DMValidation.normalizeIdleMinutes(idle)
        intranetEnabled = try c.decodeIfPresent(Bool.self, forKey: .intranetEnabled) ?? false
    }
}

/// 内网网页服务条目：不保存凭据、不建立 SSH 连接、不做端口转发
public struct IntranetService: Codable, Equatable, Identifiable {
    public var id: String
    public var host: String
    public var port: Int
    public var scheme: String
    /// 探测到的网页标题（不写回 name）
    public var title: String
    /// 用户填写的服务名（只保存用户输入，绝不写入网页标题）
    public var name: String
    /// 同步来源的已保存主机 id
    public var sourceHostId: String
    /// 同步来源的隧道 id
    public var sourceTunnelId: String

    public init(id: String, host: String, port: Int, scheme: String = "http", title: String = "",
                name: String = "", sourceHostId: String = "", sourceTunnelId: String = "") {
        self.id = id
        self.host = host
        self.port = port
        self.scheme = scheme == "https" ? "https" : "http"
        self.title = title
        self.name = name
        self.sourceHostId = sourceHostId
        self.sourceTunnelId = sourceTunnelId
    }

    enum CodingKeys: String, CodingKey { case id, host, port, scheme, title, name, sourceHostId, sourceTunnelId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? DMValidation.newId("i")
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 0
        let s = try c.decodeIfPresent(String.self, forKey: .scheme) ?? "http"
        scheme = s == "https" ? "https" : "http"
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        sourceHostId = try c.decodeIfPresent(String.self, forKey: .sourceHostId) ?? ""
        sourceTunnelId = try c.decodeIfPresent(String.self, forKey: .sourceTunnelId) ?? ""
    }
}

/// 活动会话（每个存活的控制会话一条，通过 AppCore 的 controlProcs 实时计算）
public struct SessionInfo: Codable, Equatable {
    public var hostId: String
    public var hostName: String
    public var user: String
    public var addr: String
    public var port: Int
    /// 会话开始时间（Unix 毫秒）
    public var startedAt: Int64
    /// 已运行秒数
    public var uptime: Int
    public var tunnelCount: Int
    public var sent: Int64?
    public var read: Int64?

    public init(hostId: String, hostName: String, user: String, addr: String, port: Int,
                startedAt: Int64, uptime: Int, tunnelCount: Int, sent: Int64? = nil, read: Int64? = nil) {
        self.hostId = hostId
        self.hostName = hostName
        self.user = user
        self.addr = addr
        self.port = port
        self.startedAt = startedAt
        self.uptime = uptime
        self.tunnelCount = tunnelCount
        self.sent = sent
        self.read = read
    }
}

/// 隧道连接事件（仅内存，不持久化）
public struct TunnelEvent: Codable, Equatable {
    public var time: String
    public var text: String

    public init(time: String, text: String) {
        self.time = time
        self.text = text
    }
}

public struct PersistedState: Codable {
    public var hosts: [Host]
    public var tunnels: [Tunnel]
    public var keys: [KeyInfo]
    public var settings: Settings
    public var intranet: [IntranetService]

    public init(hosts: [Host] = [], tunnels: [Tunnel] = [], keys: [KeyInfo] = [], settings: Settings = Settings(),
                intranet: [IntranetService] = []) {
        self.hosts = hosts
        self.tunnels = tunnels
        self.keys = keys
        self.settings = settings
        self.intranet = intranet
    }

    enum CodingKeys: String, CodingKey { case hosts, tunnels, keys, settings, intranet }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hosts = try c.decodeIfPresent([Host].self, forKey: .hosts) ?? []
        tunnels = try c.decodeIfPresent([Tunnel].self, forKey: .tunnels) ?? []
        keys = try c.decodeIfPresent([KeyInfo].self, forKey: .keys) ?? []
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
        intranet = try c.decodeIfPresent([IntranetService].self, forKey: .intranet) ?? []
    }
}

public struct Meta: Codable {
    public var version: String
    public var lanIp: String
    public var platform: String
    public var hostCount: Int
    public var tunnelCount: Int
    public var keyCount: Int

    public init(version: String, lanIp: String, platform: String, hostCount: Int, tunnelCount: Int, keyCount: Int) {
        self.version = version
        self.lanIp = lanIp
        self.platform = platform
        self.hostCount = hostCount
        self.tunnelCount = tunnelCount
        self.keyCount = keyCount
    }
}

public struct Snapshot: Codable {
    public var hosts: [Host]
    public var tunnels: [Tunnel]
    public var keys: [KeyInfo]
    public var settings: Settings
    public var meta: Meta
    public var defaultKeys: [KeyInfo]
    public var sessions: [SessionInfo]
    /// 按隧道 id 索引的事件记录（旧在前，新在后）
    public var events: [String: [TunnelEvent]]
    public var intranet: [IntranetService]

    public init(hosts: [Host], tunnels: [Tunnel], keys: [KeyInfo], settings: Settings, meta: Meta,
                defaultKeys: [KeyInfo] = [], sessions: [SessionInfo] = [],
                events: [String: [TunnelEvent]] = [:], intranet: [IntranetService] = []) {
        self.hosts = hosts
        self.tunnels = tunnels
        self.keys = keys
        self.settings = settings
        self.meta = meta
        self.defaultKeys = defaultKeys
        self.sessions = sessions
        self.events = events
        self.intranet = intranet
    }

    enum CodingKeys: String, CodingKey { case hosts, tunnels, keys, settings, meta, defaultKeys, sessions, events, intranet }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hosts = try c.decodeIfPresent([Host].self, forKey: .hosts) ?? []
        tunnels = try c.decodeIfPresent([Tunnel].self, forKey: .tunnels) ?? []
        keys = try c.decodeIfPresent([KeyInfo].self, forKey: .keys) ?? []
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
        meta = try c.decodeIfPresent(Meta.self, forKey: .meta) ?? Meta(version: "1.2.2", lanIp: "127.0.0.1", platform: "macOS", hostCount: 0, tunnelCount: 0, keyCount: 0)
        defaultKeys = try c.decodeIfPresent([KeyInfo].self, forKey: .defaultKeys) ?? []
        sessions = try c.decodeIfPresent([SessionInfo].self, forKey: .sessions) ?? []
        events = try c.decodeIfPresent([String: [TunnelEvent]].self, forKey: .events) ?? [:]
        intranet = try c.decodeIfPresent([IntranetService].self, forKey: .intranet) ?? []
    }
}

public struct HostFormData: Codable, Equatable {
    public var editingId: String?
    public var name: String
    public var addr: String
    public var port: Int
    public var user: String
    public var auth: String
    public var password: String
    public var keyId: String

    public init(editingId: String? = nil, name: String, addr: String, port: Int, user: String,
                auth: String, password: String, keyId: String) {
        self.editingId = editingId
        self.name = name
        self.addr = addr
        self.port = port
        self.user = user
        self.auth = auth
        self.password = password
        self.keyId = keyId
    }
}

public struct HostKeyPromptData: Codable, Equatable {
    public var id: String
    public var hostId: String
    public var hostName: String
    public var fingerprint: String
    public var oldFingerprint: String
    public var mismatch: Bool
    public var purpose: String

    public init(id: String, hostId: String, hostName: String, fingerprint: String,
                oldFingerprint: String, mismatch: Bool, purpose: String) {
        self.id = id
        self.hostId = hostId
        self.hostName = hostName
        self.fingerprint = fingerprint
        self.oldFingerprint = oldFingerprint
        self.mismatch = mismatch
        self.purpose = purpose
    }
}

public struct ConnectStateData: Codable, Equatable {
    public var sessionId: String
    public var hostId: String?
    public var hostName: String
    public var addr: String
    public var port: Int
    public var user: String
    public var auth: String
    public var steps: [Int]
    public var phase: String
    public var error: String?
    public var isNew: Bool
    public var editing: Bool

    public init(sessionId: String, hostId: String?, hostName: String, addr: String, port: Int,
                user: String, auth: String, steps: [Int], phase: String, error: String? = nil,
                isNew: Bool, editing: Bool) {
        self.sessionId = sessionId
        self.hostId = hostId
        self.hostName = hostName
        self.addr = addr
        self.port = port
        self.user = user
        self.auth = auth
        self.steps = steps
        self.phase = phase
        self.error = error
        self.isNew = isNew
        self.editing = editing
    }
}

public struct KeyActionResult: Codable, Equatable {
    public var ok: Bool
    public var keyId: String?
    public var error: String?
    public var created: Bool

    public init(ok: Bool, keyId: String? = nil, error: String? = nil, created: Bool = true) {
        self.ok = ok
        self.keyId = keyId
        self.error = error
        self.created = created
    }
}

public struct PemPickResult: Codable, Equatable {
    public var cancelled: Bool
    public var name: String?
    public var pem: String?
    public var error: String?

    public init(cancelled: Bool = false, name: String? = nil, pem: String? = nil, error: String? = nil) {
        self.cancelled = cancelled
        self.name = name
        self.pem = pem
        self.error = error
    }
}
