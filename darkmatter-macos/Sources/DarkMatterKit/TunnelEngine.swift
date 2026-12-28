import Foundation

extension AppCore {
    func genOf(_ id: String) -> Int { gens[id] ?? 0 }
    func bumpGen(_ id: String) { gens[id] = genOf(id) + 1 }

    func friendlyError(_ error: Error) -> String {
        if let e = error as? SSHError { return e.message }
        return "操作失败，请重试"
    }

    func isHostKeyError(_ error: Error) -> Bool {
        if let e = error as? SSHError {
            switch e {
            case .hostKeyUnknown, .hostKeyMismatch: return true
            default: return false
            }
        }
        return false
    }

    public func controlExited(hostId: String, proc: LiveProcess) {
        guard let cur = controlProcs[hostId], cur === proc else { return }
        controlProcs[hostId] = nil
        controlSockets[hostId] = nil
        clearSessionRuntime(hostId)
        if let i = hosts.firstIndex(where: { $0.id == hostId }), hosts[i].up {
            hosts[i].up = false
        }
        let downIds = tunnels.filter { $0.hostId == hostId && $0.status == "up" }.map { $0.id }
        for tid in downIds {
            if let i = indexOfTunnel(tid) {
                markDown(i, error: "SSH 连接已断开")
            }
        }
        persist()
        emitState()
    }

    public func stopControlForHost(_ hostId: String) async {
        if let proc = controlProcs[hostId] {
            controlProcs[hostId] = nil
            if let h = host(hostId), let sock = controlSockets[hostId] {
                ssh.stopControl(host: h, socketPath: sock)
            }
            proc.terminate()
        }
        controlSockets[hostId] = nil
        clearSessionRuntime(hostId)
        if let i = hosts.firstIndex(where: { $0.id == hostId }), hosts[i].up {
            hosts[i].up = false
        }
    }

    public func stopAllTunnelsForHost(_ hostId: String) {
        for t in tunnels where t.hostId == hostId {
            stopTunnelInternal(t.id)
        }
        persist()
        emitState()
    }

    /// 断开会话：停止该主机所有隧道 + 断开控制会话；不删除主机与映射
    public func disconnectHostSession(_ hostId: String) async {
        stopAllTunnelsForHost(hostId)
        await stopControlForHost(hostId)
        persist()
        emitState()
        toast("已断开会话")
    }

    public func ensureControl(hostId: String) async throws {
        guard let hidx = hosts.firstIndex(where: { $0.id == hostId }) else {
            throw SSHError.other("主机不存在")
        }
        let hostObj = hosts[hidx]
        if let proc = controlProcs[hostId], proc.isRunning, let sock = controlSockets[hostId],
           ssh.checkControl(host: hostObj, socketPath: sock) {
            if !hosts[hidx].up {
                hosts[hidx].up = true
                emitState()
            }
            if sessionStart[hostId] == nil { sessionEstablished(hostId) }
            touchActive(hostId)
            return
        }
        if let old = controlProcs[hostId] {
            controlProcs[hostId] = nil
            if let sock = controlSockets[hostId] { ssh.stopControl(host: hostObj, socketPath: sock) }
            old.terminate()
        }
        controlSockets[hostId] = nil
        if hosts[hidx].up { hosts[hidx].up = false }
        let kr = await ssh.fetchHostKey(addr: hostObj.addr, port: hostObj.port)
        let info: HostKeyInfo
        switch kr {
        case .failure(let e): throw e
        case .success(let k): info = k
        }
        let trusted = hostObj.hostKeyFingerprint ?? ""
        if trusted != info.fingerprint {
            if trusted.isEmpty {
                throw SSHError.hostKeyUnknown(fingerprint: info.fingerprint, keyType: info.keyType, keyData: info.keyData)
            }
            throw SSHError.hostKeyMismatch(old: trusted, fingerprint: info.fingerprint, keyType: info.keyType, keyData: info.keyData)
        }
        var password: String? = nil
        var privateKey: String? = nil
        if hostObj.auth == "key" {
            guard let k = key(hostObj.keyId) else { throw SSHError.keyMissing }
            let pem = keyPrivate(k.id)
            guard !pem.isEmpty else { throw SSHError.keyMissing }
            privateKey = pem
        } else {
            let pw = hostPassword(hostId)
            guard !pw.isEmpty else { throw SSHError.passwordMissing }
            password = pw
        }
        let sock = socketPath(for: hostId)
        ssh.writeKnownHosts(hosts)
        let res = await ssh.startControl(host: hostObj, password: password, privateKey: privateKey, socketPath: sock)
        switch res {
        case .failure(let e):
            throw e
        case .success(let proc):
            proc.onExit = { [weak self] _, _ in
                Task { @MainActor in self?.controlExited(hostId: hostId, proc: proc) }
            }
            controlProcs[hostId] = proc
            controlSockets[hostId] = sock
            sessionEstablished(hostId)
            if let i = self.hosts.firstIndex(where: { $0.id == hostId }) {
                self.hosts[i].up = true
            }
            emitState()
        }
    }

    @discardableResult
    public func startTunnel(_ id: String, quiet: Bool = false) async -> Bool {
        guard let t0 = tunnel(id) else { return false }
        if t0.status == "up" { return true }
        if busy.contains(id) || shuttingDown {
            if !quiet { toast("隧道正忙，请稍后再试") }
            return false
        }
        busy.insert(id)
        defer { busy.remove(id) }
        let g = genOf(id)
        touchActive(t0.hostId)
        if let i = indexOfTunnel(id) { tunnels[i].lastError = nil }
        do {
            try await ensureControl(hostId: t0.hostId)
            guard let cur = tunnel(id), genOf(id) == g, !shuttingDown else { return false }
            guard let hostObj = host(cur.hostId) else { throw SSHError.other("主机不存在") }
            let sock = controlSockets[cur.hostId] ?? socketPath(for: cur.hostId)
            let res = await ssh.addForward(host: hostObj, tunnel: cur, socketPath: sock)
            guard genOf(id) == g, !shuttingDown else {
                if case .success = res { ssh.cancelForward(host: hostObj, tunnel: cur, socketPath: sock) }
                return false
            }
            switch res {
            case .failure(let e):
                throw e
            case .success:
                if let i = indexOfTunnel(id) {
                    tunnels[i].status = "up"
                    tunnels[i].hb = 0
                    tunnels[i].uptime = 0
                    tunnels[i].retryIn = 0
                    tunnels[i].retries = 0
                    tunnels[i].probe = "pending"
                    tunnels[i].web = nil
                    tunnels[i].ms = 0
                    tunnels[i].lastUp = true
                    tunnels[i].lastError = nil
                }
                probeFailures.recordSuccess(id)
                logEvent(id, "启动成功")
                persist()
                emitState()
                if !quiet { toast("隧道已启动") }
                probeTunnel(id)
                return true
            }
        } catch {
            let msg = friendlyError(error)
            if let i = indexOfTunnel(id) {
                tunnels[i].status = "down"
                tunnels[i].hb = 0
                tunnels[i].ms = 0
                tunnels[i].retries = max(1, tunnels[i].retries)
                tunnels[i].retryIn = tunnels[i].retryEnabled ? DMValidation.backoffFor(tunnels[i].retries) : 0
                tunnels[i].lastError = msg
            }
            handleHostKeyError(error, tunnelId: id)
            if let i = indexOfTunnel(id), isHostKeyError(error) { tunnels[i].retryIn = 0 }
            logEvent(id, "启动失败：" + msg)
            persist()
            emitState()
            if !quiet { toast(msg) }
            return false
        }
    }

    func stopTunnelInternal(_ id: String) {
        bumpGen(id)
        if let t = tunnel(id), t.status != "off" {
            if let h = host(t.hostId), let s = controlSockets[t.hostId] {
                ssh.cancelForward(host: h, tunnel: t, socketPath: s)
            }
            logEvent(id, "已停止")
            touchActive(t.hostId)
        }
        probing.remove(id)
        probeFailures.reset(id)
        lastProbeConclusion[id] = nil
        if let i = indexOfTunnel(id) {
            tunnels[i].status = "off"
            tunnels[i].hb = 0
            tunnels[i].uptime = 0
            tunnels[i].retryIn = 0
            tunnels[i].retries = 0
            tunnels[i].ms = 0
            tunnels[i].probe = "pending"
            tunnels[i].web = nil
            tunnels[i].lastUp = false
            tunnels[i].lastError = nil
        }
    }

    public func stopTunnel(_ id: String, quiet: Bool = false) {
        guard indexOfTunnel(id) != nil else { return }
        stopTunnelInternal(id)
        persist()
        emitState()
        if !quiet { toast("隧道已停止") }
    }

    func markDown(_ i: Int, error: String) {
        let tid = tunnels[i].id
        lastProbeConclusion[tid] = nil
        logEvent(tid, "连接断开：" + error)
        probeFailures.reset(tunnels[i].id)
        tunnels[i].status = "down"
        tunnels[i].hb = 0
        tunnels[i].ms = 0
        tunnels[i].lastError = error
        if tunnels[i].retryEnabled {
            if tunnels[i].retries <= 0 { tunnels[i].retries = 1 }
            tunnels[i].retryIn = DMValidation.backoffFor(tunnels[i].retries)
        } else {
            tunnels[i].retryIn = 0
        }
    }

    func handleHostKeyError(_ error: Error, tunnelId: String) {
        guard let t = tunnel(tunnelId), let h = host(t.hostId), let e = error as? SSHError else { return }
        switch e {
        case .hostKeyUnknown(let fp, let type, let data):
            openTunnelPrompt(host: h, tunnelId: tunnelId, info: HostKeyInfo(fingerprint: fp, keyType: type, keyData: data), mismatch: false, old: "")
        case .hostKeyMismatch(let old, let fp, let type, let data):
            openTunnelPrompt(host: h, tunnelId: tunnelId, info: HostKeyInfo(fingerprint: fp, keyType: type, keyData: data), mismatch: true, old: old)
        default:
            break
        }
    }

    func openTunnelPrompt(host: Host, tunnelId: String, info: HostKeyInfo, mismatch: Bool, old: String) {
        logEvent(tunnelId, "等待确认主机指纹")
        promptCounter += 1
        let data = HostKeyPromptData(id: "p" + String(promptCounter), hostId: host.id, hostName: host.name, fingerprint: info.fingerprint, oldFingerprint: old, mismatch: mismatch, purpose: "tunnel")
        pendingPrompt = PendingPrompt(data: data, info: info, tunnelId: tunnelId, connectSessionId: nil)
        onEvent?(.hostKeyPrompt(data))
    }

    func forwardExited(tunnelId: String, proc: LiveProcess, stderr: String) {
        guard let current = forwardProcs[tunnelId], current === proc else { return }
        forwardProcs[tunnelId] = nil
        guard let i = indexOfTunnel(tunnelId), tunnels[i].status == "up" else { return }
        markDown(i, error: "SSH 连接已断开")
        persist()
        emitState()
    }

    public func attemptReconnect(_ id: String, manual: Bool = false) async {
        guard let t0 = tunnel(id), t0.status == "down", !busy.contains(id), !shuttingDown, pendingPrompt == nil else { return }
        busy.insert(id)
        defer { busy.remove(id) }
        let g = genOf(id)
        touchActive(t0.hostId)
        let attemptNo = max(1, tunnel(id)?.retries ?? 1)
        logEvent(id, manual ? "手动重试" : "自动重连尝试（第 \(attemptNo) 次）")
        if let i = indexOfTunnel(id) { tunnels[i].retryIn = 0 }
        emitState()
        do {
            try await ensureControl(hostId: t0.hostId)
            guard let cur = tunnel(id), cur.status == "down", genOf(id) == g, !shuttingDown else { return }
            guard let hostObj = host(cur.hostId) else { throw SSHError.other("主机不存在") }
            let sock = controlSockets[cur.hostId] ?? socketPath(for: cur.hostId)
            let res = await ssh.addForward(host: hostObj, tunnel: cur, socketPath: sock)
            guard genOf(id) == g, let now = tunnel(id), now.status == "down" else {
                if case .success = res { ssh.cancelForward(host: hostObj, tunnel: cur, socketPath: sock) }
                return
            }
            switch res {
            case .failure(let e):
                throw e
            case .success:
                if let i = indexOfTunnel(id) {
                    tunnels[i].status = "up"
                    tunnels[i].hb = 0
                    tunnels[i].uptime = 0
                    tunnels[i].retryIn = 0
                    tunnels[i].retries = 0
                    tunnels[i].reconnected += 1
                    tunnels[i].ms = 0
                    tunnels[i].lastUp = true
                    tunnels[i].lastError = nil
                    tunnels[i].probe = "pending"
                    tunnels[i].web = nil
                }
                probeFailures.recordSuccess(id)
                logEvent(id, "自动重连成功")
                touchActive(t0.hostId)
                persist()
                emitState()
                toast("已自动重连")
                probeTunnel(id)
            }
        } catch {
            if let i = indexOfTunnel(id), tunnels[i].status == "down" {
                if isHostKeyError(error) {
                    tunnels[i].retryIn = 0
                    tunnels[i].lastError = friendlyError(error)
                    handleHostKeyError(error, tunnelId: id)
                } else {
                    tunnels[i].retries += 1
                    tunnels[i].retryIn = tunnels[i].retryEnabled ? DMValidation.backoffFor(tunnels[i].retries) : 0
                    tunnels[i].lastError = friendlyError(error)
                }
            }
            persist()
            emitState()
        }
    }

    public func tick() {
        let hbSec = max(1, settings.hbSeconds)
        var changed = false
        let ids = tunnels.map { $0.id }
        for id in ids {
            guard let i = indexOfTunnel(id) else { continue }
            if tunnels[i].status == "up" {
                tunnels[i].uptime += 1
                tunnels[i].hb += 1
                changed = true
                if tunnels[i].hb >= hbSec {
                    tunnels[i].hb = 0
                    probeTunnel(id)
                }
            } else if tunnels[i].status == "down" {
                changed = true
                if tunnels[i].retryEnabled && pendingPrompt == nil {
                    if tunnels[i].retryIn > 0 {
                        tunnels[i].retryIn -= 1
                        if tunnels[i].retryIn <= 0 && !busy.contains(id) {
                            Task { @MainActor in await self.attemptReconnect(id) }
                        }
                    } else if !busy.contains(id) {
                        Task { @MainActor in await self.attemptReconnect(id) }
                    }
                }
            }
        }
        checkIdleSessions()
        sampleTrafficIfNeeded()
        if changed || !controlProcs.isEmpty { emitState() }
    }

    /// 空闲会话自动释放：无运行中隧道/重试中隧道/待确认指纹，且空闲超过 idleMinutes 分钟
    func checkIdleSessions() {
        let idleMin = settings.idleMinutes
        guard idleMin > 0 else { return }
        let now = nowMs()
        let threshold = Int64(idleMin) * 60_000
        for (hid, proc) in Array(controlProcs) {
            guard proc.isRunning, let h = host(hid) else { continue }
            let hostTunnels = tunnels.filter { $0.hostId == hid }
            if hostTunnels.contains(where: { $0.status == "up" }) { continue }
            if hostTunnels.contains(where: { $0.status == "down" && $0.retryEnabled }) { continue }
            if let pp = pendingPrompt,
               pp.data.hostId == hid || pp.tunnelId.map({ tunnel($0)?.hostId == hid }) == true { continue }
            let last = lastActive[hid] ?? sessionStart[hid] ?? now
            if now - last >= threshold {
                for t in hostTunnels { logEvent(t.id, "SSH 会话因空闲已自动释放") }
                lastActive[hid] = now
                toast("已自动释放空闲会话：" + h.name)
                persist()
                emitState()
                Task { @MainActor in
                    await self.stopControlForHost(hid)
                    self.persist()
                    self.emitState()
                }
            }
        }
    }

    /// 异步采样控制 ssh 进程流量：nettop 节流 >= 2s，仅在会话存活时采样
    func sampleTrafficIfNeeded() {
        let now = Date().timeIntervalSince1970
        for (hid, proc) in Array(controlProcs) {
            guard proc.isRunning else { continue }
            if sampleInFlight.contains(hid) { continue }
            if let last = lastSampleAt[hid], now - last < 2.0 { continue }
            lastSampleAt[hid] = now
            sampleInFlight.insert(hid)
            let pid = proc.pid
            Task.detached(priority: .utility) { [weak self] in
                let res = await ProcessRunner.run(
                    executable: "/usr/bin/nettop",
                    args: ["-P", "-x", "-l", "1", "-J", "bytes_in,bytes_out", "-p", String(pid)],
                    timeout: 3
                )
                let bytes = TrafficSample.parseNettop(res.stdout, pid: pid)
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.sampleInFlight.remove(hid)
                    if let bytes, self.controlProcs[hid] != nil {
                        self.traffic[hid] = bytes
                    }
                }
            }
        }
    }

    func probeTunnel(_ id: String) {
        guard let t = tunnel(id), t.status == "up" else { return }
        if probing.contains(id) { return }
        probing.insert(id)
        let wantHttp = t.probe == "pending" || DMValidation.isWebPort(t.rp)
        let scheme: String
        if let w = t.web {
            scheme = w.scheme
        } else if DMValidation.isWebPort(t.rp) {
            scheme = DMValidation.defaultScheme(t.rp)
        } else {
            scheme = "http"
        }
        Task { @MainActor in
            let res = await ProbeService.probe(port: t.lp, scheme: scheme, wantHttp: wantHttp)
            self.finishProbe(id, res, wantHttp: wantHttp)
        }
    }

    func finishProbe(_ id: String, _ p: ProbeResult, wantHttp: Bool) {
        probing.remove(id)
        print("PROBE_RESULT id=" + id + " alive=" + String(p.alive) + " web=" + String(p.web) + " title=" + p.title + " status=" + String(p.status) + " err=" + p.error + " timedOut=" + String(p.timedOut) + " webConclusive=" + String(p.webConclusive))
        guard let i = indexOfTunnel(id), tunnels[i].status == "up" else { return }
        if !p.alive {
            let failures = probeFailures.recordFailure(id)
            if probeFailures.shouldDisconnect(id) {
                probeFailures.reset(id)
                let dead = tunnels[i]
                if let h = host(dead.hostId), let s = controlSockets[dead.hostId] {
                    ssh.cancelForward(host: h, tunnel: dead, socketPath: s)
                }
                markDown(i, error: "SSH 连接已断开")
                persist()
                emitState()
            } else {
                print("PROBE_TOLERATE id=" + id + " consecutiveFailures=" + String(failures))
                persist()
                emitState()
            }
            return
        }
        probeFailures.recordSuccess(id)
        if p.latencyMs > 0 { tunnels[i].ms = p.latencyMs }
        let wasPending = tunnels[i].probe == "pending"
        if wantHttp {
            if p.web {
                tunnels[i].probe = "done"
                let scheme = (p.scheme == "https" || p.scheme == "http") ? p.scheme : DMValidation.defaultScheme(tunnels[i].rp)
                let title = p.title.isEmpty ? "网页服务" : p.title
                let status = p.status > 0 ? p.status : 200
                tunnels[i].web = WebInfo(title: title, scheme: scheme, status: status)
                if wasPending { toast("探测完成：网页服务") }
                let conclusion = "网页服务（" + scheme + " " + String(status) + "）"
                if lastProbeConclusion[id] != conclusion {
                    lastProbeConclusion[id] = conclusion
                    logEvent(id, "服务探测结论：" + conclusion)
                }
            } else if p.webConclusive {
                tunnels[i].probe = "done"
                tunnels[i].web = nil
                if wasPending { toast("探测完成：非网页服务（TCP）") }
                let conclusion = "非网页服务（TCP）"
                if lastProbeConclusion[id] != conclusion {
                    lastProbeConclusion[id] = conclusion
                    logEvent(id, "服务探测结论：" + conclusion)
                }
            } else {
                print("PROBE_INCONCLUSIVE id=" + id + " timedOut=" + String(p.timedOut))
            }
        } else {
            tunnels[i].probe = "done"
            let conclusion = "TCP 端口可达"
            if lastProbeConclusion[id] != conclusion {
                lastProbeConclusion[id] = conclusion
                logEvent(id, "服务探测结论：" + conclusion)
            }
        }
        persist()
        emitState()
    }

    public func sendHeartbeat(_ id: String) {
        guard let i = indexOfTunnel(id) else { return }
        if tunnels[i].status == "up" {
            toast("正在发送心跳")
            tunnels[i].hb = 0
            probeTunnel(id)
            emitState()
        } else {
            toast("隧道运行中才能发送心跳")
        }
    }

    public func reconnectNow(_ id: String) async {
        guard let t = tunnel(id) else { return }
        if t.status == "up" {
            sendHeartbeat(id)
            return
        }
        if busy.contains(id) {
            toast("隧道正忙，请稍后再试")
            return
        }
        if let i = indexOfTunnel(id) { tunnels[i].retryIn = 0 }
        await attemptReconnect(id, manual: true)
    }

    public func toggleRetry(_ id: String, enabled: Bool) {
        guard let i = indexOfTunnel(id) else { return }
        tunnels[i].retryEnabled = enabled
        if tunnels[i].status == "down" {
            if enabled {
                if tunnels[i].retries <= 0 { tunnels[i].retries = 1 }
                tunnels[i].retryIn = DMValidation.backoffFor(tunnels[i].retries)
            } else {
                tunnels[i].retryIn = 0
            }
        }
        persist()
        emitState()
    }

    public func batchStart(_ ids: [String]? = nil) async {
        let targets: [String]
        if let ids {
            targets = ids.filter { tunnel($0)?.status != "up" }
        } else {
            targets = tunnels.filter { $0.status != "up" }.map { $0.id }
        }
        if targets.isEmpty {
            toast("所有隧道都已连接")
            return
        }
        var ok = 0
        var fail = 0
        for id in targets {
            let r = await startTunnel(id, quiet: true)
            if r { ok += 1 } else { fail += 1 }
        }
        if ok > 0 && fail == 0 {
            toast("已启动 " + String(ok) + " 条隧道")
        } else if ok > 0 && fail > 0 {
            toast("已启动 " + String(ok) + " 条，" + String(fail) + " 条失败")
        } else if fail > 0 {
            toast("启动失败，请打开隧道查看原因")
        } else {
            toast("没有需要启动的隧道")
        }
    }

    public func restoreLast() async {
        let ids = tunnels.filter { $0.lastUp && $0.status != "up" }.map { $0.id }
        if ids.isEmpty { return }
        await batchStart(ids)
    }

    public func batchStop() {
        var n = 0
        for t in tunnels where t.status != "off" {
            stopTunnelInternal(t.id)
            n += 1
        }
        persist()
        emitState()
        toast(n > 0 ? "已停止 " + String(n) + " 条隧道" : "没有正在运行的隧道")
    }

    public func handleForeground() {
        var changed = false
        if refreshDefaultKeys() { changed = true }
        let ids = tunnels.map { $0.id }
        for id in ids {
            guard let i = indexOfTunnel(id) else { continue }
            if tunnels[i].status == "up" {
                tunnels[i].hb = 0
                changed = true
                probeTunnel(id)
            } else if tunnels[i].status == "down" && tunnels[i].retryEnabled && pendingPrompt == nil && !busy.contains(id) {
                tunnels[i].retryIn = 0
                changed = true
                Task { @MainActor in await self.attemptReconnect(id) }
            }
        }
        if changed { emitState() }
    }

    public func handleNetworkChange(available: Bool, graceSeconds: TimeInterval = 2.5) {
        if !available {
            if networkOffline { return }
            networkOffline = true
            networkGraceTask?.cancel()
            let ns = UInt64(max(0, graceSeconds) * 1_000_000_000)
            networkGraceTask = Task { @MainActor [weak self] in
                do {
                    try await Task.sleep(nanoseconds: ns)
                } catch {
                    return
                }
                guard let self, self.networkOffline else { return }
                self.networkGraceTask = nil
                self.teardownForNetworkLoss()
            }
            return
        }
        networkOffline = false
        networkGraceTask?.cancel()
        networkGraceTask = nil
        var changed = false
        let ids = tunnels.map { $0.id }
        for id in ids {
            guard let i = indexOfTunnel(id) else { continue }
            if tunnels[i].status == "up" {
                tunnels[i].hb = 0
                changed = true
                probeTunnel(id)
            } else if tunnels[i].status == "down" && tunnels[i].retryEnabled && pendingPrompt == nil && !busy.contains(id) {
                tunnels[i].retryIn = 0
                changed = true
                Task { @MainActor in await self.attemptReconnect(id) }
            }
        }
        if changed { emitState() }
    }

    func teardownForNetworkLoss() {
        for i in tunnels.indices where tunnels[i].status == "up" {
            let downT = tunnels[i]
            if let h = host(downT.hostId), let s = controlSockets[downT.hostId] {
                ssh.cancelForward(host: h, tunnel: downT, socketPath: s)
            }
            markDown(i, error: "网络已断开")
        }
        let cids = Array(controlProcs.keys)
        for hid in cids {
            guard let proc = controlProcs[hid] else { continue }
            controlProcs[hid] = nil
            clearSessionRuntime(hid)
            if let s = controlSockets[hid] {
                let placeholder = host(hid) ?? Host(id: hid, name: "", addr: "", port: 22, user: "")
                ssh.stopControl(host: placeholder, socketPath: s)
            }
            proc.terminate()
            if let i = hosts.firstIndex(where: { $0.id == hid }) { hosts[i].up = false }
        }
        controlSockets.removeAll()
        persist()
        emitState()
    }
}
