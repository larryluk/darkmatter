import Foundation

public struct HostKeyInfo: Equatable {
    public let fingerprint: String
    public let keyType: String
    public let keyData: String
}

public enum SSHError: LocalizedError, Equatable {
    case dns
    case connectFailed
    case timeout
    case authPassword
    case authKey
    case hostKeyUnknown(fingerprint: String, keyType: String, keyData: String)
    case hostKeyMismatch(old: String, fingerprint: String, keyType: String, keyData: String)
    case keyMissing
    case keyInvalid
    case passwordMissing
    case portInUse
    case handshake
    case hostKeyRejected
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .dns: return "无法解析主机地址，请检查服务器地址"
        case .connectFailed: return "无法连接到主机，请检查地址、端口与网络"
        case .timeout: return "连接超时，请检查网络后重试"
        case .authPassword: return "密码认证失败，请检查用户名和密码"
        case .authKey: return "密钥认证失败，请确认公钥已加入远程主机的 authorized_keys"
        case .hostKeyUnknown: return "请确认主机指纹后继续"
        case .hostKeyMismatch: return "主机指纹已变更，请确认后重试"
        case .keyMissing: return "密钥不存在，请重新选择密钥"
        case .keyInvalid: return "密钥无效，请重新导入"
        case .passwordMissing: return "请重新输入主机密码"
        case .portInUse: return "本地端口已被占用，请更换本地端口"
        case .handshake: return "SSH 握手失败，无法建立安全连接"
        case .hostKeyRejected: return "主机指纹校验失败，请重试"
        case .other(let m): return m
        }
    }

    public var message: String { errorDescription ?? "SSH 连接失败，请重试" }
}

public final class SSHService {
    public let baseDir: URL
    public let knownHostsPath: String
    public let askpassPath: String
    public let agent: SSHAgent

    public init(baseDir: URL, agent: SSHAgent) {
        self.baseDir = baseDir
        self.knownHostsPath = "/tmp/dm-" + String(getuid()) + "-known_hosts"
        self.askpassPath = baseDir.appendingPathComponent("askpass.sh").path
        self.agent = agent
        prepare()
    }

    public func prepare() {
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        let script = #"""
#!/bin/sh
printf '%s\n' "$DARKMATTER_SSH_PASSWORD"
"""#
        try? (script + "\n").write(toFile: askpassPath, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askpassPath)
        if !FileManager.default.fileExists(atPath: knownHostsPath) {
            try? "".write(toFile: knownHostsPath, atomically: true, encoding: .utf8)
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: knownHostsPath)
    }

    public func hostToken(_ addr: String, _ port: Int) -> String {
        if port == 22 { return addr }
        return "[" + addr + "]:" + String(port)
    }

    public func writeKnownHosts(_ hosts: [Host]) {
        var lines: [String] = []
        for h in hosts {
            guard let t = h.hostKeyType, let d = h.hostKeyData, !t.isEmpty, !d.isEmpty else { continue }
            lines.append(hostToken(h.addr, h.port) + " " + t + " " + d)
        }
        let text = lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
        try? text.write(toFile: knownHostsPath, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: knownHostsPath)
    }

    public func fetchHostKey(addr: String, port: Int) async -> Result<HostKeyInfo, SSHError> {
        let chk = NetUtil.tcpCheck(host: addr, port: port, timeout: 10)
        switch chk {
        case .dnsFailure: return .failure(.dns)
        case .refused: return .failure(.connectFailed)
        case .timeout: return .failure(.timeout)
        case .other: return .failure(.connectFailed)
        case .ok: break
        }
        let r = await ProcessRunner.run(
            executable: "/usr/bin/ssh-keyscan",
            args: ["-T", "8", "-p", String(port), addr],
            timeout: 20
        )
        var candidates: [(String, String)] = []
        for line in r.stdout.split(separator: "\n") {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("#") { continue }
            let parts = s.split(separator: " ", omittingEmptySubsequences: true)
            if parts.count >= 3 {
                candidates.append((String(parts[1]), String(parts[2])))
            }
        }
        let priority: [String: Int] = [
            "ssh-ed25519": 0,
            "ecdsa-sha2-nistp256": 1,
            "ecdsa-sha2-nistp384": 2,
            "ecdsa-sha2-nistp521": 3,
            "ssh-rsa": 4
        ]
        candidates.sort { (priority[$0.0] ?? 9) < (priority[$1.0] ?? 9) }
        for (type, data) in candidates {
            if let fp = NetUtil.sha256Fingerprint(keyDataBase64: data) {
                return .success(HostKeyInfo(fingerprint: fp, keyType: type, keyData: data))
            }
        }
        let err = r.stderr.lowercased()
        if err.contains("timed out") || err.contains("timeout") { return .failure(.timeout) }
        return .failure(.handshake)
    }

    public func checkControl(host: Host, socketPath: String) -> Bool {
        let r = ProcessRunner.runSync(
            executable: "/usr/bin/ssh",
            args: [
                "-S", socketPath, "-O", "check",
                "-o", "BatchMode=yes",
                "-o", "StrictHostKeyChecking=no",
                "-o", "UserKnownHostsFile=/dev/null",
                "-p", String(host.port),
                host.user + "@" + host.addr
            ],
            timeout: 5
        )
        return r.status == 0
    }

    public func stopControl(host: Host, socketPath: String) {
        _ = ProcessRunner.runSync(
            executable: "/usr/bin/ssh",
            args: [
                "-S", socketPath, "-O", "exit",
                "-o", "BatchMode=yes",
                "-o", "StrictHostKeyChecking=no",
                "-o", "UserKnownHostsFile=/dev/null",
                "-p", String(host.port),
                host.user + "@" + host.addr
            ],
            timeout: 3
        )
        try? FileManager.default.removeItem(atPath: socketPath)
    }

    private func classifyControlError(_ text: String, auth: String) -> SSHError {
        let low = text.lowercased()
        if low.contains("permission denied") {
            return auth == "key" ? .authKey : .authPassword
        }
        if low.contains("could not resolve hostname") || low.contains("name or service not known") || low.contains("nodename nor servname") {
            return .dns
        }
        if low.contains("connection refused") { return .connectFailed }
        if low.contains("timed out") || low.contains("timeout") { return .timeout }
        if low.contains("no route to host") || low.contains("network is unreachable") { return .connectFailed }
        if low.contains("host key verification failed") || low.contains("remote host identification has changed") {
            return .hostKeyRejected
        }
        if low.contains("no matching host key type") || low.contains("no matching key exchange") || low.contains("kex_exchange_identification") {
            return .handshake
        }
        if low.contains("connection reset") || low.contains("broken pipe") || low.contains("closed by remote host") {
            return .other("与主机的连接已断开，请重试")
        }
        return .other("SSH 连接失败，请重试")
    }

    public func startControl(host: Host, password: String?, privateKey: String?, socketPath: String) async -> Result<LiveProcess, SSHError> {
        try? FileManager.default.removeItem(atPath: socketPath)
        var args: [String] = ["-M", "-N", "-T", "-S", socketPath]
        args += ["-o", "ControlMaster=yes", "-o", "ControlPersist=no", "-o", "ControlPath=" + socketPath]
        args += ["-o", "StrictHostKeyChecking=yes", "-o", "UserKnownHostsFile=" + knownHostsPath, "-o", "GlobalKnownHostsFile=/dev/null"]
        args += ["-o", "ConnectTimeout=15", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=4"]
        args += ["-o", "LogLevel=ERROR", "-o", "NumberOfPasswordPrompts=1"]
        var env: [String: String]? = nil
        if host.auth == "key" {
            guard let privateKey, !privateKey.isEmpty else { return .failure(.keyMissing) }
            let ok = await agent.addKey(privateKey)
            guard ok else { return .failure(.authKey) }
            args += ["-o", "PreferredAuthentications=publickey", "-o", "PubkeyAuthentication=yes", "-o", "PasswordAuthentication=no", "-o", "KbdInteractiveAuthentication=no", "-o", "BatchMode=yes", "-o", "IdentityAgent=" + agent.socketPath, "-o", "IdentityFile=none"]
        } else {
            guard let pw = password, !pw.isEmpty else { return .failure(.passwordMissing) }
            args += ["-o", "PreferredAuthentications=password,keyboard-interactive", "-o", "PubkeyAuthentication=no", "-o", "KbdInteractiveAuthentication=yes", "-o", "IdentityAgent=none", "-o", "IdentityFile=none"]
            env = [
                "DARKMATTER_SSH_PASSWORD": pw,
                "SSH_ASKPASS": askpassPath,
                "SSH_ASKPASS_REQUIRE": "force",
                "DISPLAY": ":0"
            ]
        }
        args += ["-p", String(host.port), host.user + "@" + host.addr]
        let proc: LiveProcess
        do {
            proc = try LiveProcess(executable: "/usr/bin/ssh", args: args, env: env, label: "control-" + host.id)
        } catch {
            return .failure(.other("无法启动 SSH 客户端，请重试"))
        }
        do {
            try proc.start()
        } catch {
            return .failure(.other("无法启动 SSH 客户端，请重试"))
        }
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if !proc.isRunning { break }
            if checkControl(host: host, socketPath: socketPath) {
                return .success(proc)
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        if proc.isRunning {
            proc.terminate()
            return .failure(.timeout)
        }
        try? await Task.sleep(nanoseconds: 150_000_000)
        let err = proc.stderrText()
        return .failure(classifyControlError(err, auth: host.auth))
    }

    public func startForward(host: Host, tunnel: Tunnel, socketPath: String) async -> Result<LiveProcess, SSHError> {
        if !NetUtil.isLocalPortFree(port: tunnel.lp, allowLan: tunnel.lan) {
            return .failure(.portInUse)
        }
        let bind = tunnel.lan ? "0.0.0.0" : "127.0.0.1"
        let rhost = DMValidation.effectiveRemoteHost(tunnel.rhost)
        let fwd = bind + ":" + String(tunnel.lp) + ":" + rhost + ":" + String(tunnel.rp)
        let args: [String] = [
            "-S", socketPath, "-N", "-T",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ControlMaster=no",
            "-o", "ControlPath=" + socketPath,
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=15",
            "-o", "LogLevel=ERROR",
            "-L", fwd,
            "-p", String(host.port),
            host.user + "@" + host.addr
        ]
        let proc: LiveProcess
        do {
            proc = try LiveProcess(executable: "/usr/bin/ssh", args: args, label: "forward-" + tunnel.id)
        } catch {
            return .failure(.other("无法启动隧道，请重试"))
        }
        do {
            try proc.start()
        } catch {
            return .failure(.other("无法启动隧道，请重试"))
        }
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            if !proc.isRunning { break }
            if NetUtil.tcpCheck(host: "127.0.0.1", port: tunnel.lp, timeout: 0.12) == .ok {
                return .success(proc)
            }
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        if proc.isRunning {
            proc.terminate()
            return .failure(.other("隧道启动超时，请重试"))
        }
        try? await Task.sleep(nanoseconds: 200_000_000)
        let rawErr = proc.stderrText()
        print("FORWARD_RAW[" + rawErr + "] exit=" + String(proc.process.terminationStatus))
        let err = rawErr.lowercased()
        if err.contains("control socket") || err.contains("mux") || err.contains("connection refused") {
            return .failure(.other("SSH 连接已断开，请重试"))
        }
        if err.contains("address already in use") || err.contains("cannot listen to port") {
            return .failure(.portInUse)
        }
        print("FORWARD_STDERR[" + err + "] exit=" + String(proc.process.terminationStatus))
        return .failure(.other("隧道启动失败，请重试"))
    }
}
