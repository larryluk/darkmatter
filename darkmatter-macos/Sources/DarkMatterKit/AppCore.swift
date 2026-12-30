import Foundation

public enum CoreEvent {
    case state(Snapshot)
    case toast(String)
    case hostKeyPrompt(HostKeyPromptData)
    case hostKeyResolved
    case connectState(ConnectStateData)
    case keyResult(KeyActionResult)
    case hostEdit(HostFormData)
    case systemTheme(Bool)
    case tunnelAdded(ok: Bool, error: String?)
    case intranetAdded(ok: Bool, id: String?, error: String?)
    case intranetSync(IntranetSyncResult)
    case hostSaved(ok: Bool, error: String?, editing: Bool)
}

public struct ConnectSession {
    var id: String
    var draft: HostFormData
    var hostId: String?
    var newHostId: String?
    var isNew: Bool
    var editing: Bool
    var password: String
    var keyId: String
    var steps: [Int]
    var phase: String
    var trustInfo: HostKeyInfo?
    var attempt: Int
}

public struct PendingPrompt {
    var data: HostKeyPromptData
    var info: HostKeyInfo
    var tunnelId: String?
    var connectSessionId: String?
}

@MainActor
public final class AppCore {
    public let store: StateStore
    public let secrets: SecretStore
    public let agent: SSHAgent
    public let ssh: SSHService
    public let version: String = "1.2.2"

    public var hosts: [Host] = []
    public var tunnels: [Tunnel] = []
    public var keys: [KeyInfo] = []
    public var intranet: [IntranetService] = []
    /// 内网网页服务同步进行中（防重入）
    public var intranetSyncing = false
    public var defaultKeys: [KeyInfo] = []
    public var settings = Settings()
    public let sshDirectory: URL
    private var lastDefaultKeysSignature: String?
    public var onEvent: ((CoreEvent) -> Void)?

    public var controlProcs: [String: LiveProcess] = [:]
    public var controlSockets: [String: String] = [:]
    public var forwardProcs: [String: LiveProcess] = [:]
    public var busy: Set<String> = []
    public var probing: Set<String> = []
    public var gens: [String: Int] = [:]
    public var probeFailures = ProbeFailureTracker()
    var networkOffline = false
    var networkGraceTask: Task<Void, Never>?
    public var ticker: Timer?
    public var shuttingDown = false
    public var connectSession: ConnectSession?
    public var pendingPrompt: PendingPrompt?
    private var waiter: CheckedContinuation<Bool, Never>?
    var promptCounter = 0
    public var lanIP: String = "127.0.0.1"
    public var systemDark: Bool = false

    // MARK: 活动会话 / 事件记录（仅内存，不持久化）
    /// 每条隧道最近 50 条连接事件（旧在前，新在后）
    public var eventLog: [String: [TunnelEvent]] = [:]
    /// 控制会话建立时间（Unix 毫秒）
    public var sessionStart: [String: Int64] = [:]
    /// 每主机最近活跃时间（Unix 毫秒），用于空闲会话自动释放
    public var lastActive: [String: Int64] = [:]
    /// 每主机最近一次 nettop 采样的累计字节数
    public var traffic: [String: TrafficBytes] = [:]
    var sampleInFlight: Set<String> = []
    var lastSampleAt: [String: TimeInterval] = [:]
    /// 每条隧道最近一次服务探测结论（用于只在首次/结论变化时记录事件）
    var lastProbeConclusion: [String: String] = [:]

    public init(directory: URL? = nil, secrets: SecretStore? = nil, sshDirectory: URL? = nil) {
        self.sshDirectory = sshDirectory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh", isDirectory: true)
        self.store = StateStore(directory: directory)
        self.secrets = secrets ?? KeychainSecretStore()
        let suffix = directory == nil ? "app" : "test"
        self.agent = SSHAgent(socketPath: "/tmp/dm-agent-" + String(getuid()) + "-" + suffix + ".sock")
        self.ssh = SSHService(baseDir: store.directory, agent: agent)
        store.ensureDirectory()
        if directory == nil { AppCleanup.killStale() }
        load()
    }

    public func load() {
        store.ensureDirectory()
        let st = store.load() ?? PersistedState()
        hosts = st.hosts.map { h in
            var c = h
            c.up = false
            return c
        }
        tunnels = st.tunnels.map { t in
            var c = t
            c.status = "off"
            c.hb = 0
            c.uptime = 0
            c.retries = 0
            c.retryIn = 0
            c.ms = 0
            c.probe = "pending"
            c.web = nil
            c.lastError = nil
            return c
        }
        keys = st.keys
        settings = st.settings
        intranet = st.intranet
        defaultKeys = DefaultKeys.scan(directory: sshDirectory)
        lastDefaultKeysSignature = DefaultKeys.signature(directory: sshDirectory)
        lanIP = NetUtil.lanIPAddress()
        ssh.writeKnownHosts(hosts)
    }

    @discardableResult
    public func refreshDefaultKeys(force: Bool = false) -> Bool {
        let sig = DefaultKeys.signature(directory: sshDirectory)
        if !force, sig == lastDefaultKeysSignature { return false }
        let before = defaultKeys
        let scanned = DefaultKeys.scan(directory: sshDirectory)
        defaultKeys = scanned
        lastDefaultKeysSignature = DefaultKeys.signature(directory: sshDirectory)
        return scanned != before
    }

    public func isDefaultKey(_ id: String) -> Bool {
        return defaultKeys.contains(where: { $0.id == id })
    }

    public func persist() {
        store.save(PersistedState(hosts: hosts, tunnels: tunnels, keys: keys, settings: settings, intranet: intranet))
    }

    public func snapshot() -> Snapshot {
        let meta = Meta(version: version, lanIp: lanIP, platform: "macOS", hostCount: hosts.count, tunnelCount: tunnels.count, keyCount: keys.count + defaultKeys.count)
        return Snapshot(hosts: hosts, tunnels: tunnels, keys: keys, settings: settings, meta: meta, defaultKeys: defaultKeys,
                        sessions: sessionInfos(), events: eventLog, intranet: intranet)
    }

    public func nowMs() -> Int64 {
        return Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// 存活控制会话列表（每主机一条）
    public func sessionInfos() -> [SessionInfo] {
        let now = nowMs()
        var out: [SessionInfo] = []
        for (hid, proc) in controlProcs {
            guard proc.isRunning, let h = host(hid) else { continue }
            let start = sessionStart[hid] ?? now
            let up = Int(max(0, now - start) / 1000)
            let count = tunnels.filter { $0.hostId == hid && $0.status == "up" }.count
            let t = traffic[hid]
            out.append(SessionInfo(hostId: hid, hostName: h.name, user: h.user, addr: h.addr, port: h.port,
                                   startedAt: start, uptime: up, tunnelCount: count,
                                   sent: t?.sent, read: t?.read))
        }
        return out.sorted { $0.startedAt < $1.startedAt }
    }

    /// 追加一条隧道事件（环形缓冲最多 50 条）
    public func logEvent(_ tunnelId: String, _ text: String) {
        var arr = eventLog[tunnelId] ?? []
        arr.append(TunnelEvent(time: DMValidation.clockTime(), text: text))
        if arr.count > 50 { arr.removeFirst(arr.count - 50) }
        eventLog[tunnelId] = arr
    }

    func touchActive(_ hostId: String) {
        lastActive[hostId] = nowMs()
    }

    func sessionEstablished(_ hostId: String) {
        let now = nowMs()
        sessionStart[hostId] = now
        lastActive[hostId] = now
        traffic[hostId] = nil
        lastSampleAt[hostId] = nil
    }

    func clearSessionRuntime(_ hostId: String) {
        sessionStart[hostId] = nil
        traffic[hostId] = nil
        lastSampleAt[hostId] = nil
        sampleInFlight.remove(hostId)
        lastActive[hostId] = nil
    }

    public func emitState() {
        onEvent?(.state(snapshot()))
    }

    public func toast(_ text: String) {
        onEvent?(.toast(text))
    }

    public func setSystemDark(_ dark: Bool) {
        systemDark = dark
        onEvent?(.systemTheme(dark))
    }

    public func host(_ id: String) -> Host? {
        return hosts.first(where: { $0.id == id })
    }

    public func tunnel(_ id: String) -> Tunnel? {
        return tunnels.first(where: { $0.id == id })
    }

    public func key(_ id: String) -> KeyInfo? {
        if let k = keys.first(where: { $0.id == id }) { return k }
        return defaultKeys.first(where: { $0.id == id })
    }

    public func indexOfTunnel(_ id: String) -> Int? {
        return tunnels.firstIndex(where: { $0.id == id })
    }

    public func socketPath(for hostId: String) -> String {
        return "/tmp/dm-" + String(getuid()) + "-" + hostId + ".sock"
    }

    public func hostPassword(_ id: String) -> String {
        return secrets.get(account: "host." + id) ?? ""
    }

    public func setHostPassword(_ id: String, _ pw: String) {
        if pw.isEmpty {
            secrets.delete(account: "host." + id)
        } else {
            _ = secrets.set(pw, account: "host." + id)
        }
    }

    public func keyPrivate(_ id: String) -> String {
        if keys.contains(where: { $0.id == id }) {
            return secrets.get(account: "key." + id) ?? ""
        }
        if let k = defaultKeys.first(where: { $0.id == id }), let p = k.path {
            return (try? String(contentsOfFile: p, encoding: .utf8)) ?? ""
        }
        return ""
    }

    public func setKeyPrivate(_ id: String, _ pem: String) {
        if pem.isEmpty {
            secrets.delete(account: "key." + id)
        } else {
            _ = secrets.set(pem, account: "key." + id)
        }
    }

    public func editHost(_ hostId: String) {
        guard let h = host(hostId) else { return }
        let draft = HostFormData(
            editingId: h.id, name: h.name, addr: h.addr, port: h.port, user: h.user,
            auth: h.auth, password: h.auth == "password" ? hostPassword(h.id) : "", keyId: h.keyId
        )
        onEvent?(.hostEdit(draft))
    }

    public func saveHostEdit(_ form: HostFormData) async {
        guard let eid = form.editingId, let idx = hosts.firstIndex(where: { $0.id == eid }) else {
            onEvent?(.hostSaved(ok: false, error: "主机不存在", editing: true))
            return
        }
        let wasUp = hosts[idx].up
        let old = hosts[idx]
        var h = old
        h.name = form.name.trimmingCharacters(in: .whitespacesAndNewlines)
        h.addr = form.addr.trimmingCharacters(in: .whitespacesAndNewlines)
        h.port = form.port
        h.user = form.user.trimmingCharacters(in: .whitespacesAndNewlines)
        h.auth = form.auth
        h.keyId = form.auth == "key" ? form.keyId : ""
        if h.addr != old.addr || h.port != old.port {
            h.hostKeyFingerprint = nil
            h.hostKeyType = nil
            h.hostKeyData = nil
        }
        if h.auth == "password" {
            setHostPassword(h.id, form.password)
        } else {
            setHostPassword(h.id, "")
        }
        hosts[idx] = h
        if wasUp {
            stopAllTunnelsForHost(h.id)
            await stopControlForHost(h.id)
        }
        ssh.writeKnownHosts(hosts)
        persist()
        emitState()
        toast("主机已保存")
        onEvent?(.hostSaved(ok: true, error: nil, editing: true))
    }

    /// 仅保存新主机（不自动连接）；连接由隧道启动时自动建立
    public func saveNewHost(_ form: HostFormData) async {
        let name = form.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let addr = form.addr.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = form.user.trimmingCharacters(in: .whitespacesAndNewlines)
        let auth = form.auth == "key" ? "key" : "password"
        func fail(_ msg: String) {
            toast(msg)
            onEvent?(.hostSaved(ok: false, error: msg, editing: false))
        }
        if name.isEmpty { fail("请填写名称"); return }
        if addr.isEmpty { fail("请填写主机地址"); return }
        if !DMValidation.isValidRemoteHost(addr) { fail("请输入有效的 IP 或域名"); return }
        if form.port < 1 || form.port > 65535 { fail("端口需为 1 到 65535 之间的整数"); return }
        if user.isEmpty { fail("请填写用户名"); return }
        if auth == "key" {
            guard key(form.keyId) != nil else { fail("请选择一把密钥"); return }
        } else if form.password.isEmpty {
            fail("请填写密码")
            return
        }
        if hosts.contains(where: { $0.addr == addr && $0.port == form.port && $0.user == user }) {
            fail("已存在相同主机")
            return
        }
        let h = Host(id: DMValidation.newId("h"), name: name, addr: addr, port: form.port, user: user,
                     auth: auth, keyId: auth == "key" ? form.keyId : "", up: false)
        if auth == "password" { setHostPassword(h.id, form.password) }
        hosts.append(h)
        ssh.writeKnownHosts(hosts)
        persist()
        emitState()
        toast("主机已保存")
        onEvent?(.hostSaved(ok: true, error: nil, editing: false))
    }

    public func deleteHost(_ id: String) async {
        let tunnelIds = tunnels.filter { $0.hostId == id }.map { $0.id }
        for tid in tunnelIds {
            stopTunnelInternal(tid)
            eventLog[tid] = nil
            lastProbeConclusion[tid] = nil
        }
        tunnels.removeAll(where: { $0.hostId == id })
        await stopControlForHost(id)
        clearSessionRuntime(id)
        setHostPassword(id, "")
        hosts.removeAll(where: { $0.id == id })
        ssh.writeKnownHosts(hosts)
        persist()
        emitState()
        toast("已删除主机")
    }

    public func deleteTunnel(_ id: String) {
        stopTunnelInternal(id)
        eventLog[id] = nil
        lastProbeConclusion[id] = nil
        tunnels.removeAll(where: { $0.id == id })
        persist()
        emitState()
        toast("已删除映射")
    }

    public func setThemeMode(_ mode: String) {
        guard ["system", "light", "dark"].contains(mode) else { return }
        settings.themeMode = mode
        persist()
        emitState()
    }

    public func setHbSeconds(_ sec: Int) {
        guard DMValidation.hbOptions.contains(sec) else { return }
        settings.hbSeconds = sec
        persist()
        emitState()
    }

    public func setDefaultLan(_ on: Bool) {
        settings.defaultLan = on
        persist()
        emitState()
    }

    public func setAutoReconnect(_ on: Bool) {
        settings.autoReconnect = on
        persist()
        emitState()
    }

    public func setIntranetEnabled(_ on: Bool) {
        settings.intranetEnabled = on
        persist()
        emitState()
    }

    /// 修改隧道名：trim 后保存，允许空串（清空名字）
    public func renameTunnel(id: String, name: String) {
        guard let i = indexOfTunnel(id) else { return }
        tunnels[i].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        persist()
        emitState()
    }

    /// 空闲自动释放会话：0 = 一直不释放；1...1440 = 分钟数
    public func setIdleMinutes(_ minutes: Int) {
        settings.idleMinutes = DMValidation.normalizeIdleMinutes(minutes)
        persist()
        emitState()
    }

    public func createKey(name: String, bits: Int) async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            toast("请填写密钥名称")
            onEvent?(.keyResult(KeyActionResult(ok: false, error: "请填写密钥名称")))
            return
        }
        let res = await KeyTools.generate(bits: bits)
        switch res {
        case .failure(let e):
            let msg = e.errorDescription ?? "密钥创建失败，请重试"
            toast(msg)
            onEvent?(.keyResult(KeyActionResult(ok: false, error: msg)))
        case .success(let mat):
            let k = KeyInfo(id: DMValidation.newId("k"), name: clean, bits: mat.bits, origin: "应用内创建", date: DMValidation.todayString(), fingerprint: mat.fingerprint, publicKey: mat.publicKey)
            keys.insert(k, at: 0)
            setKeyPrivate(k.id, mat.privateKey)
            persist()
            emitState()
            toast("密钥对已创建")
            onEvent?(.keyResult(KeyActionResult(ok: true, keyId: k.id)))
        }
    }

    public func importKey(name: String, pem: String) async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            toast("请填写密钥名称")
            onEvent?(.keyResult(KeyActionResult(ok: false, error: "请填写密钥名称")))
            return
        }
        if pem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            toast("请粘贴私钥内容")
            onEvent?(.keyResult(KeyActionResult(ok: false, error: "请粘贴私钥内容")))
            return
        }
        let res = await KeyTools.normalize(pem: pem)
        switch res {
        case .failure(let e):
            let msg = e.errorDescription ?? "私钥导入失败"
            toast(msg)
            onEvent?(.keyResult(KeyActionResult(ok: false, error: msg)))
        case .success(let mat):
            let k = KeyInfo(id: DMValidation.newId("k"), name: clean, bits: mat.bits, origin: "导入", date: DMValidation.todayString(), fingerprint: mat.fingerprint, publicKey: mat.publicKey)
            keys.insert(k, at: 0)
            setKeyPrivate(k.id, mat.privateKey)
            persist()
            emitState()
            toast("已导入密钥 " + clean)
            onEvent?(.keyResult(KeyActionResult(ok: true, keyId: k.id)))
        }
    }

    public func deleteKey(_ id: String) {
        if isDefaultKey(id) {
            toast("默认密钥由 ~/.ssh 管理，无法在应用内删除")
            return
        }
        keys.removeAll(where: { $0.id == id })
        secrets.delete(account: "key." + id)
        persist()
        emitState()
        toast("已删除密钥")
    }

    public func clearCredentials() async {
        for h in hosts {
            secrets.delete(account: "host." + h.id)
        }
        for k in keys {
            secrets.delete(account: "key." + k.id)
        }
        for h in hosts {
            stopAllTunnelsForHost(h.id)
            await stopControlForHost(h.id)
        }
        keys.removeAll()
        persist()
        emitState()
        toast("已清除所有凭据")
    }

    private func isCurrent(_ sid: String, _ attempt: Int) -> Bool {
        guard let s = connectSession else { return false }
        return s.id == sid && s.attempt == attempt
    }

    private func waitForPrompt() async -> Bool {
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            self.waiter = cont
        }
    }

    private func resumeWaiter(_ value: Bool) {
        if let w = waiter {
            waiter = nil
            w.resume(returning: value)
        }
    }

    private func connectData(_ s: ConnectSession, phase: String, error: String?) -> ConnectStateData {
        let hid = s.hostId ?? s.newHostId
        return ConnectStateData(
            sessionId: s.id, hostId: hid, hostName: s.draft.name, addr: s.draft.addr,
            port: s.draft.port, user: s.draft.user, auth: s.draft.auth, steps: s.steps,
            phase: phase, error: error, isNew: s.isNew, editing: s.editing
        )
    }

    private func beginSession(draft: HostFormData, hostId: String?, isNew: Bool) -> ConnectSession {
        resumeWaiter(false)
        pendingPrompt = nil
        var s = ConnectSession(
            id: DMValidation.newId("c"), draft: draft, hostId: hostId,
            newHostId: isNew ? DMValidation.newId("h") : nil, isNew: isNew, editing: false,
            password: draft.password, keyId: draft.keyId, steps: [1, 0, 0],
            phase: "connecting", trustInfo: nil, attempt: 0
        )
        if isNew { s.draft.editingId = nil }
        connectSession = s
        return s
    }

    public func connectDraft(_ form: HostFormData) {
        let name = form.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let addr = form.addr.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = form.user.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dup = hosts.first(where: { $0.addr == addr && $0.port == form.port && $0.user == user }) {
            toast("已存在相同主机，直接连接")
            startConnectExisting(dup.id)
            return
        }
        var draft = form
        draft.name = name
        draft.addr = addr
        draft.user = user
        draft.editingId = nil
        let s = beginSession(draft: draft, hostId: nil, isNew: true)
        onEvent?(.connectState(connectData(s, phase: "connecting", error: nil)))
        runConnect(s.id, 0)
    }

    public func startConnectExisting(_ hostId: String) {
        guard let h = host(hostId) else { return }
        let draft = HostFormData(
            editingId: h.id, name: h.name, addr: h.addr, port: h.port, user: h.user,
            auth: h.auth, password: h.auth == "password" ? hostPassword(h.id) : "", keyId: h.keyId
        )
        let s = beginSession(draft: draft, hostId: h.id, isNew: false)
        onEvent?(.connectState(connectData(s, phase: "connecting", error: nil)))
        runConnect(s.id, 0)
    }

    public func retryConnect(_ sid: String) {
        guard var s = connectSession, s.id == sid else { return }
        resumeWaiter(false)
        pendingPrompt = nil
        s.attempt += 1
        s.steps = [1, 0, 0]
        s.phase = "connecting"
        s.trustInfo = nil
        connectSession = s
        onEvent?(.connectState(connectData(s, phase: "connecting", error: nil)))
        runConnect(sid, s.attempt)
    }

    public func connectToEdit(_ sid: String) {
        guard let s = connectSession, s.id == sid else { return }
        resumeWaiter(false)
        pendingPrompt = nil
        var draft = s.draft
        draft.editingId = s.hostId
        draft.password = s.password
        connectSession = nil
        onEvent?(.hostEdit(draft))
    }

    private func failConnect(_ sid: String, _ attempt: Int, _ message: String) {
        guard isCurrent(sid, attempt), let s = connectSession else { return }
        resumeWaiter(false)
        pendingPrompt = nil
        onEvent?(.connectState(connectData(s, phase: "failed", error: message)))
    }

    private func cancelConnect(_ sid: String, _ attempt: Int) {
        guard isCurrent(sid, attempt), let s = connectSession else { return }
        connectSession = nil
        pendingPrompt = nil
        onEvent?(.connectState(connectData(s, phase: "cancelled", error: nil)))
    }

    private func setSteps(_ sid: String, _ attempt: Int, _ steps: [Int]) {
        guard isCurrent(sid, attempt), var s = connectSession else { return }
        s.steps = steps
        connectSession = s
        onEvent?(.connectState(connectData(s, phase: "connecting", error: nil)))
    }

    private func runConnect(_ sid: String, _ attempt: Int) {
        Task { @MainActor in
            guard self.isCurrent(sid, attempt), let s = self.connectSession else { return }
            let draft = s.draft
            let hostForAuthId = s.hostId ?? s.newHostId ?? DMValidation.newId("h")
            var password = s.password
            if draft.auth == "password" && password.isEmpty {
                if let hid = s.hostId { password = self.hostPassword(hid) }
            }
            let keyRes = await self.ssh.fetchHostKey(addr: draft.addr, port: draft.port)
            guard self.isCurrent(sid, attempt) else { return }
            let info: HostKeyInfo
            switch keyRes {
            case .failure(let e):
                self.failConnect(sid, attempt, e.message)
                return
            case .success(let k):
                info = k
            }
            let trusted = s.hostId.flatMap { self.host($0)?.hostKeyFingerprint } ?? ""
            if trusted != info.fingerprint {
                let mismatch = !trusted.isEmpty
                self.promptCounter += 1
                let data = HostKeyPromptData(
                    id: "p" + String(self.promptCounter), hostId: s.hostId ?? "",
                    hostName: draft.name, fingerprint: info.fingerprint,
                    oldFingerprint: trusted, mismatch: mismatch, purpose: "connect"
                )
                self.pendingPrompt = PendingPrompt(data: data, info: info, tunnelId: nil, connectSessionId: sid)
                self.onEvent?(.hostKeyPrompt(data))
                let ok = await self.waitForPrompt()
                guard self.isCurrent(sid, attempt) else { return }
                if !ok {
                    self.cancelConnect(sid, attempt)
                    return
                }
                self.connectSession?.trustInfo = info
            } else {
                self.connectSession?.trustInfo = info
            }
            guard self.isCurrent(sid, attempt), let cur = self.connectSession, let trustedNow = cur.trustInfo else { return }
            if let hid = cur.hostId, let idx = self.hosts.firstIndex(where: { $0.id == hid }) {
                self.hosts[idx].hostKeyFingerprint = trustedNow.fingerprint
                self.hosts[idx].hostKeyType = trustedNow.keyType
                self.hosts[idx].hostKeyData = trustedNow.keyData
            }
            var hostForAuth: Host
            if let h = cur.hostId.flatMap({ self.host($0) }) {
                hostForAuth = h
            } else {
                hostForAuth = Host(
                    id: hostForAuthId, name: draft.name, addr: draft.addr, port: draft.port,
                    user: draft.user, auth: draft.auth, keyId: draft.keyId,
                    hostKeyFingerprint: trustedNow.fingerprint,
                    hostKeyType: trustedNow.keyType, hostKeyData: trustedNow.keyData, up: false
                )
            }
            var privateKey: String? = nil
            if draft.auth == "key" {
                guard let k = self.key(draft.keyId) else {
                    self.failConnect(sid, attempt, SSHError.keyMissing.message)
                    return
                }
                let pem = self.keyPrivate(k.id)
                if pem.isEmpty {
                    self.failConnect(sid, attempt, SSHError.keyMissing.message)
                    return
                }
                privateKey = pem
            } else if password.isEmpty {
                self.failConnect(sid, attempt, "请填写密码")
                return
            }
            if cur.hostId == nil {
                var temp = self.hosts
                temp.append(hostForAuth)
                self.ssh.writeKnownHosts(temp)
            } else {
                self.ssh.writeKnownHosts(self.hosts)
            }
            self.setSteps(sid, attempt, [2, 1, 0])
            let socket = self.socketPath(for: hostForAuthId)
            let res = await self.ssh.startControl(
                host: hostForAuth,
                password: password.isEmpty ? nil : password,
                privateKey: privateKey,
                socketPath: socket
            )
            guard self.isCurrent(sid, attempt) else {
                if case .success(let p) = res { p.terminate() }
                return
            }
            switch res {
            case .failure(let e):
                self.failConnect(sid, attempt, e.message)
            case .success(let proc):
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard self.isCurrent(sid, attempt) else { proc.terminate(); return }
                self.setSteps(sid, attempt, [2, 2, 1])
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard self.isCurrent(sid, attempt) else { proc.terminate(); return }
                self.setSteps(sid, attempt, [2, 2, 2])
                proc.onExit = { [weak self] _, _ in
                    Task { @MainActor in self?.controlExited(hostId: hostForAuthId, proc: proc) }
                }
                self.controlProcs[hostForAuthId] = proc
                self.controlSockets[hostForAuthId] = socket
                self.sessionEstablished(hostForAuthId)
                var finalHost: Host
                if let hid = cur.hostId, let idx = self.hosts.firstIndex(where: { $0.id == hid }) {
                    self.hosts[idx].hostKeyFingerprint = trustedNow.fingerprint
                    self.hosts[idx].hostKeyType = trustedNow.keyType
                    self.hosts[idx].hostKeyData = trustedNow.keyData
                    self.hosts[idx].up = true
                    finalHost = self.hosts[idx]
                } else {
                    let newHost = Host(
                        id: hostForAuthId, name: draft.name, addr: draft.addr, port: draft.port,
                        user: draft.user, auth: draft.auth, keyId: draft.keyId,
                        hostKeyFingerprint: trustedNow.fingerprint,
                        hostKeyType: trustedNow.keyType, hostKeyData: trustedNow.keyData, up: true
                    )
                    self.hosts.append(newHost)
                    if newHost.auth == "password" { self.setHostPassword(newHost.id, password) }
                    finalHost = newHost
                }
                self.ssh.writeKnownHosts(self.hosts)
                self.persist()
                self.emitState()
                self.toast("已连接 " + finalHost.name)
                let done = ConnectStateData(
                    sessionId: sid, hostId: finalHost.id, hostName: finalHost.name,
                    addr: finalHost.addr, port: finalHost.port, user: finalHost.user,
                    auth: finalHost.auth, steps: [2, 2, 2], phase: "success",
                    error: nil, isNew: cur.isNew, editing: cur.editing
                )
                self.onEvent?(.connectState(done))
                self.connectSession = nil
            }
        }
    }

    public func answerHostKey(id: String, trust: Bool) {
        guard let p = pendingPrompt, p.data.id == id else { return }
        pendingPrompt = nil
        if p.data.purpose == "connect" {
            if trust {
                if let sid = p.connectSessionId, let s = connectSession, s.id == sid {
                    connectSession?.trustInfo = p.info
                    resumeWaiter(true)
                } else {
                    resumeWaiter(false)
                }
            } else {
                resumeWaiter(false)
            }
            onEvent?(.hostKeyResolved)
            return
        }
        if trust {
            if let hid = p.data.hostId.isEmpty ? nil : p.data.hostId, let idx = hosts.firstIndex(where: { $0.id == hid }) {
                hosts[idx].hostKeyFingerprint = p.info.fingerprint
                hosts[idx].hostKeyType = p.info.keyType
                hosts[idx].hostKeyData = p.info.keyData
                ssh.writeKnownHosts(hosts)
                persist()
                emitState()
            }
        } else if let tid = p.tunnelId, let i = indexOfTunnel(tid) {
            tunnels[i].retryIn = 0
            emitState()
        }
        onEvent?(.hostKeyResolved)
        if trust, let tid = p.tunnelId {
            Task { @MainActor in
                _ = await self.startTunnel(tid, quiet: false)
            }
        }
    }

    public func startTicker() {
        if ticker != nil { return }
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    public func shutdown() {
        shuttingDown = true
        networkGraceTask?.cancel()
        networkGraceTask = nil
        ticker?.invalidate()
        ticker = nil
        resumeWaiter(false)
        persist()
        for (_, proc) in forwardProcs { proc.terminate() }
        forwardProcs.removeAll()
        for (hid, proc) in controlProcs {
            if let h = host(hid), let sock = controlSockets[hid] {
                ssh.stopControl(host: h, socketPath: sock)
            }
            proc.terminate()
        }
        controlProcs.removeAll()
        controlSockets.removeAll()
        sessionStart.removeAll()
        traffic.removeAll()
        lastSampleAt.removeAll()
        sampleInFlight.removeAll()
        lastActive.removeAll()
        agent.shutdown()
    }
}
