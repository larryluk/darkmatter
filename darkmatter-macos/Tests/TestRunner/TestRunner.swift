import Foundation
import Darwin
import DarkMatterKit
import CryptoKit

var failures = 0
var passes = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { passes += 1; print("PASS " + msg) } else { failures += 1; print("FAIL " + msg) }
}
func section(_ name: String) { print(""); print("== " + name + " ==") }

func tempDir(_ tag: String) -> URL {
    let u = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("dm-test-" + tag + "-" + UUID().uuidString)
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

func genFixtureKey(_ dir: URL, _ name: String, type: String, passphrase: String = "", bits: Int? = nil) {
    var args = ["-q", "-t", type, "-N", passphrase, "-C", "", "-f", dir.appendingPathComponent(name).path]
    if let bits { args += ["-b", String(bits)] }
    let r = ProcessRunner.runSync(executable: "/usr/bin/ssh-keygen", args: args, timeout: 30)
    if r.status != 0 { print("WARN fixture keygen failed: " + name + " status=" + String(r.status)) }
}

@MainActor
func testDefaultKeysCore(sshDir: URL, stateDir: URL) async {
    let secrets = MemorySecretStore()
    let core = AppCore(directory: stateDir, secrets: secrets, sshDirectory: sshDir)
    check(core.defaultKeys.count == 3, "AppCore 加载默认密钥 scan 结果 (count=3)")
    guard let dk = core.defaultKeys.first(where: { $0.name == "a_ed25519" }) else {
        check(false, "AppCore 默认密钥含 a_ed25519")
        return
    }
    check(core.key(dk.id) == dk, "key() 解析默认密钥")
    check(core.isDefaultKey(dk.id), "isDefaultKey 识别默认密钥")
    let pem = core.keyPrivate(dk.id)
    check(!pem.isEmpty && pem.contains("PRIVATE KEY"), "keyPrivate 读取默认私钥 PEM")
    let fileText = dk.path.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
    check(!fileText.isEmpty && pem == fileText, "keyPrivate 返回文件原文")
    check(secrets.get(account: "key." + dk.id) == nil, "默认私钥不写入 SecretStore")
    let snap = core.snapshot()
    check(snap.defaultKeys.count == 3 && snap.keys.isEmpty, "snapshot 含 defaultKeys")
    check(snap.meta.keyCount == snap.keys.count + snap.defaultKeys.count, "snapshot meta.keyCount 包含默认密钥")
    core.persist()
    let stateText = (try? String(contentsOf: core.store.stateURL, encoding: .utf8)) ?? ""
    check(!stateText.isEmpty, "state.json 已写入")
    check(!stateText.contains("PRIVATE KEY"), "state.json 不含私钥内容")
    check(!stateText.contains(dk.id), "state.json 不含默认密钥 id")
    check(core.keyPrivate("no-such-id").isEmpty, "未知 id 私钥为空")
    check(core.refreshDefaultKeys() == false, "无变化时 refresh 返回 false")
    var toasts: [String] = []
    core.onEvent = { ev in
        if case .toast(let t) = ev { toasts.append(t) }
    }
    core.deleteKey(dk.id)
    check(core.isDefaultKey(dk.id) && core.defaultKeys.count == 3, "deleteKey 不删除默认密钥")
    check(toasts.contains("默认密钥由 ~/.ssh 管理，无法在应用内删除"), "deleteKey(default) 发出提示 toast")
    await core.clearCredentials()
    check(core.keys.isEmpty, "clearCredentials 清空用户密钥")
    check(core.defaultKeys.count == 3, "clearCredentials 保留默认密钥")
    check(core.key(dk.id) != nil && !core.keyPrivate(dk.id).isEmpty, "clearCredentials 后默认密钥仍可用")
    genFixtureKey(sshDir, "id_new", type: "ed25519")
    check(core.refreshDefaultKeys() == true, "新增密钥文件后 refresh 返回 true")
    check(core.defaultKeys.count == 4, "refresh 更新 defaultKeys")
    check(core.refreshDefaultKeys() == false, "再次 refresh 无变化返回 false")
}

func testUnit() async {
    section("validation")
    check(DMValidation.parsePort("22") == 22, "端口 22 合法")
    check(DMValidation.parsePort(" 65535 ") == 65535, "端口 65535 合法")
    check(DMValidation.parsePort("0") == nil, "端口 0 非法")
    check(DMValidation.parsePort("65536") == nil, "端口 65536 非法")
    check(DMValidation.parsePort("abc") == nil, "端口字母非法")
    check(DMValidation.parsePort("") == nil, "端口空非法")
    check(DMValidation.isValidRemoteHost("") == true, "远程主机留空合法")
    check(DMValidation.isValidRemoteHost("127.0.0.1") == true, "IPv4 合法")
    check(DMValidation.isValidRemoteHost("example.com") == true, "域名合法")
    check(DMValidation.isValidRemoteHost("my-host.example.com") == true, "带连字符域名合法")
    check(DMValidation.isValidRemoteHost("abc") == false, "单段 abc 非法")
    check(DMValidation.isValidRemoteHost("999.1.1.1") == false, "999.1.1.1 非法")
    check(DMValidation.isValidRemoteHost("bad host") == false, "空格非法")
    check(DMValidation.effectiveRemoteHost("  ") == "127.0.0.1", "远程主机默认 127.0.0.1")
    check(DMValidation.backoffFor(1) == 2 && DMValidation.backoffFor(2) == 4 && DMValidation.backoffFor(3) == 8 && DMValidation.backoffFor(9) == 8, "退避 2/4/8/8")
    check(DMValidation.defaultScheme(443) == "https" && DMValidation.defaultScheme(8443) == "https" && DMValidation.defaultScheme(8080) == "http", "默认协议")
    check(DMValidation.formatDuration(738) == "12 分 18 秒", "运行时长格式")

    section("state store")
    let sdir = tempDir("state")
    defer { try? FileManager.default.removeItem(at: sdir) }
    let store = StateStore(directory: sdir)
    let host = Host(id: "h1", name: "n", addr: "1.2.3.4", port: 22, user: "u", auth: "password")
    let tunnel = Tunnel(id: "t1", hostId: "h1", rp: 8080, lp: 18080, rhost: "", lan: true, retryEnabled: false)
    store.save(PersistedState(hosts: [host], tunnels: [tunnel], keys: [], settings: Settings(themeMode: "dark", hbSeconds: 30, defaultLan: true, autoReconnect: false)))
    let loaded = store.load()
    check(loaded?.hosts.first?.name == "n", "主机持久化")
    check(loaded?.tunnels.first?.rp == 8080, "映射持久化")
    check(loaded?.tunnels.first?.status == "off", "重启后隧道为已停止")
    check(loaded?.settings.themeMode == "dark" && loaded?.settings.hbSeconds == 30, "设置持久化")
    check(loaded?.settings.defaultLan == true && loaded?.settings.autoReconnect == false, "默认项持久化")

    section("local port detection")
    let lport = 23456
    check(NetUtil.isLocalPortFree(port: lport, allowLan: true), "空闲端口 23456")
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(UInt16(lport).bigEndian)
    addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    let rc = withUnsafePointer(to: &addr) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
            bind(fd, sp, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    _ = listen(fd, 4)
    check(rc == 0, "测试监听绑定成功")
    check(!NetUtil.isLocalPortFree(port: lport, allowLan: true), "监听后判定占用(0.0.0.0)")
    check(!NetUtil.isLocalPortFree(port: lport, allowLan: false), "监听后判定占用(127.0.0.1)")
    let tc = NetUtil.tcpCheck(host: "127.0.0.1", port: lport, timeout: 1)
    if case .ok = tc { check(true, "tcpCheck 命中监听端口") } else { check(false, "tcpCheck 命中监听端口") }
    close(fd)
    check(NetUtil.isLocalPortFree(port: lport, allowLan: true), "关闭后端口空闲")

    section("keys")
    let gen = await KeyTools.generate(bits: 2048)
    switch gen {
    case .failure(let e):
        check(false, "生成 2048 RSA 密钥: " + (e.errorDescription ?? ""))
    case .success(let mat):
        check(mat.bits == 2048, "生成 2048 位 RSA")
        check(mat.privateKey.contains("PRIVATE KEY"), "私钥为 PEM 文本")
        check(mat.publicKey.hasPrefix("ssh-rsa "), "公钥为 OpenSSH 格式")
        check(mat.fingerprint.hasPrefix("SHA256:"), "指纹 SHA256 前缀")
        let imp = await KeyTools.normalize(pem: mat.privateKey)
        switch imp {
        case .success(let m2): check(m2.fingerprint == mat.fingerprint, "导入同一私钥指纹一致")
        case .failure: check(false, "导入自己生成的私钥")
        }
    }
    let bad = await KeyTools.normalize(pem: "hello world")
    if case .success = bad { check(false, "无效私钥导入应失败") } else { check(true, "无效私钥导入失败") }
    let bad2 = await KeyTools.generate(bits: 1234)
    if case .success = bad2 { check(false, "非法长度应失败") } else { check(true, "非法长度被拒绝") }

    section("default keys")
    let sshDir = tempDir("defaultkeys-ssh")
    let dkStateDir = tempDir("defaultkeys-state")
    defer {
        try? FileManager.default.removeItem(at: sshDir)
        try? FileManager.default.removeItem(at: dkStateDir)
    }
    genFixtureKey(sshDir, "a_ed25519", type: "ed25519")
    genFixtureKey(sshDir, "b_rsa", type: "rsa", bits: 2048)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sshDir.appendingPathComponent("a_ed25519").path)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sshDir.appendingPathComponent("b_rsa").path)
    func expectedInfo(_ name: String) -> (fp: String, bits: Int)? {
        let pubPath = sshDir.appendingPathComponent(name + ".pub").path
        let r = ProcessRunner.runSync(executable: "/usr/bin/ssh-keygen", args: ["-lf", pubPath], timeout: 15)
        guard r.status == 0 else { return nil }
        let parts = r.stdout.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2, let bits = Int(parts[0]) else { return nil }
        return (String(parts[1]), bits)
    }
    let scanned1 = DefaultKeys.scan(directory: sshDir)
    let scanned2 = DefaultKeys.scan(directory: sshDir)
    check(scanned1.count == 2, "scan 仅返回 2 个可用的未加密私钥 (got=" + String(scanned1.count) + ")")
    check(scanned1.map { $0.name } == ["a_ed25519", "b_rsa"], "scan 按文件名排序")
    check(scanned1 == scanned2, "两次 scan 结果一致")
    check(scanned1.map { $0.id } == scanned2.map { $0.id }, "两次 scan id 稳定")
    check(scanned1.allSatisfy { $0.id.hasPrefix("dk_") && $0.id.count == 3 + 24 }, "id 为 dk_ + 24 位十六进制")
    check(scanned1.allSatisfy { $0.origin == DefaultKeys.origin && DefaultKeys.origin == "默认密钥" }, "origin 为 默认密钥")
    check(scanned1.allSatisfy { $0.path != nil && $0.path!.hasPrefix("/") }, "path 为绝对路径")
    check(scanned1.allSatisfy { $0.date.count == 10 && $0.date.contains("-") }, "date 为 yyyy-MM-dd")
    if let ed = scanned1.first(where: { $0.name == "a_ed25519" }), let exp = expectedInfo("a_ed25519") {
        check(ed.publicKey.hasPrefix("ssh-ed25519 "), "ED25519 公钥前缀")
        check(ed.bits == exp.bits && exp.bits == 256, "ED25519 bits=256")
        check(ed.fingerprint == exp.fp && ed.fingerprint.hasPrefix("SHA256:"), "ED25519 指纹匹配 ssh-keygen")
        let pubLine = (try? String(contentsOfFile: sshDir.appendingPathComponent("a_ed25519.pub").path, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        check(!pubLine.isEmpty && pubLine.hasPrefix(ed.publicKey), "ED25519 派生公钥与 .pub 一致")
        check(ed.path == sshDir.appendingPathComponent("a_ed25519").path || ed.path == sshDir.standardizedFileURL.appendingPathComponent("a_ed25519").path, "path 指向私钥文件")
    } else {
        check(false, "scan 含 a_ed25519")
    }
    if let rsa = scanned1.first(where: { $0.name == "b_rsa" }), let exp = expectedInfo("b_rsa") {
        check(rsa.publicKey.hasPrefix("ssh-rsa "), "RSA 公钥前缀")
        check(rsa.bits == exp.bits && exp.bits >= 2048, "RSA bits 匹配")
        check(rsa.fingerprint == exp.fp, "RSA 指纹匹配 ssh-keygen")
    } else {
        check(false, "scan 含 b_rsa")
    }
    let sigBase = DefaultKeys.signature(directory: sshDir)
    // 应跳过的条目
    genFixtureKey(sshDir, "encrypted", type: "ed25519", passphrase: "pass123")
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sshDir.appendingPathComponent("encrypted").path)
    let edPath = sshDir.appendingPathComponent("a_ed25519")
    let edData = try? Data(contentsOf: edPath)
    let loosePath = sshDir.appendingPathComponent("loose_key")
    FileManager.default.createFile(atPath: loosePath.path, contents: edData)
    try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: loosePath.path)
    let hiddenPath = sshDir.appendingPathComponent(".hidden_key")
    FileManager.default.createFile(atPath: hiddenPath.path, contents: edData)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: hiddenPath.path)
    let copyPath = sshDir.appendingPathComponent("c_copy_rsa")
    let rsaData = try? Data(contentsOf: sshDir.appendingPathComponent("b_rsa"))
    FileManager.default.createFile(atPath: copyPath.path, contents: rsaData)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copyPath.path)
    let nonKeyPath = sshDir.appendingPathComponent("notes")
    FileManager.default.createFile(atPath: nonKeyPath.path, contents: Data("hello world, not a key".utf8))
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: nonKeyPath.path)
    let cfgPath = sshDir.appendingPathComponent("config")
    FileManager.default.createFile(atPath: cfgPath.path, contents: Data("Host example\n  HostName example.com\n".utf8))
    let knownPath = sshDir.appendingPathComponent("known_hosts")
    FileManager.default.createFile(atPath: knownPath.path, contents: Data("example.com ssh-ed25519 AAAA\n".utf8))
    let orphanPub = sshDir.appendingPathComponent("orphan.pub")
    FileManager.default.createFile(atPath: orphanPub.path, contents: Data("ssh-ed25519 AAAA orphan\n".utf8))
    let symlinkPath = sshDir.appendingPathComponent("symlink_key")
    try? FileManager.default.createSymbolicLink(at: symlinkPath, withDestinationURL: edPath)
    let skippedScan = DefaultKeys.scan(directory: sshDir)
    check(skippedScan.count == 2, "跳过加密/0644/隐藏/重复/非密钥/config/known_hosts/orphan pub/symlink (got=" + String(skippedScan.count) + ")")
    check(skippedScan.map { $0.name } == ["a_ed25519", "b_rsa"], "重复指纹去重保留排序靠前者")
    check(skippedScan.first(where: { $0.name == "b_rsa" }) != nil, "去重保留 b_rsa 而非 c_copy_rsa")
    check(DefaultKeys.signature(directory: sshDir) != sigBase, "signature 在文件变化后不同")
    let sigBeforeNew = DefaultKeys.signature(directory: sshDir)
    genFixtureKey(sshDir, "d_new", type: "ed25519")
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sshDir.appendingPathComponent("d_new").path)
    check(DefaultKeys.signature(directory: sshDir) != sigBeforeNew, "signature 在新增密钥后变化")
    check(DefaultKeys.scan(directory: sshDir).count == 3, "新增密钥后可扫到 3 个")
    let missingDir = sshDir.appendingPathComponent("does-not-exist")
    let missingSig = DefaultKeys.signature(directory: missingDir)
    check(missingSig.contains("missing"), "缺失目录 signature 含 marker")
    check(DefaultKeys.scan(directory: missingDir).isEmpty, "缺失目录 scan 返回空")
    check(DefaultKeys.signature(directory: missingDir) == missingSig, "缺失目录 signature 稳定")
    // AppCore 集成（使用包含 3 个可用密钥的 sshDir）
    await testDefaultKeysCore(sshDir: sshDir, stateDir: dkStateDir)

    section("pem file validation")
    let pdir = tempDir("pem")
    defer { try? FileManager.default.removeItem(at: pdir) }
    let empty = pdir.appendingPathComponent("empty.pem")
    FileManager.default.createFile(atPath: empty.path, contents: Data())
    check(PemFileReader.read(url: empty).error == "选中的文件内容为空", "空文件提示")
    let big = pdir.appendingPathComponent("big.pem")
    FileManager.default.createFile(atPath: big.path, contents: Data(repeating: 65, count: 131073))
    check(PemFileReader.read(url: big).error == "私钥文件过大，请选择 128 KB 以内的 PEM 文件", "大文件提示")
    let bin = pdir.appendingPathComponent("bin.pem")
    FileManager.default.createFile(atPath: bin.path, contents: Data([0, 1, 2, 3]))
    check(PemFileReader.read(url: bin).error == "选中的不是文本格式的私钥文件", "非文本提示")
    let ok = pdir.appendingPathComponent("id_rsa_ok.pem")
    FileManager.default.createFile(atPath: ok.path, contents: Data("-----BEGIN OPENSSH PRIVATE KEY-----".utf8))
    let r = PemFileReader.read(url: ok)
    check(r.name == "id_rsa_ok" && r.error == nil, "读取私钥文件并取名称")
}

func testLiveSSH() async {
    section("live ssh (127.0.0.1:2222)")
    let agent = SSHAgent(socketPath: "/tmp/dm-agent-test-" + String(getpid()) + ".sock")
    let base = tempDir("live")
    let svc = SSHService(baseDir: base, agent: agent)
    let keyRes = await svc.fetchHostKey(addr: "127.0.0.1", port: 2222)
    guard case .success(let info) = keyRes else {
        check(false, "ssh-keyscan 127.0.0.1:2222")
        return
    }
    check(info.fingerprint.hasPrefix("SHA256:"), "获取主机指纹 " + info.fingerprint)
    let host = Host(id: "h1", name: "t", addr: "127.0.0.1", port: 2222, user: "tester", auth: "password", keyId: "", hostKeyFingerprint: info.fingerprint, hostKeyType: info.keyType, hostKeyData: info.keyData)
    svc.writeKnownHosts([host])
    let sock = "/tmp/dm-it-" + String(getpid()) + ".sock"
    let res = await svc.startControl(host: host, password: "secret", privateKey: nil, socketPath: sock)
    switch res {
    case .failure(let e):
        check(false, "密码连接控制会话: " + e.message)
    case .success(let proc):
        check(true, "密码连接控制会话成功")
        check(NetUtil.isLocalPortFree(port: 23457, allowLan: true), "本地 23457 空闲")
        let t = Tunnel(id: "t1", hostId: host.id, rp: 18080, lp: 23457, rhost: "", lan: true, retryEnabled: true)
        let f = await svc.addForward(host: host, tunnel: t, socketPath: sock)
        switch f {
        case .failure(let e):
            check(false, "启动端口转发: " + e.message)
        case .success:
            check(true, "启动端口转发成功")
            let tc = NetUtil.tcpCheck(host: "127.0.0.1", port: 23457, timeout: 2)
            if case .ok = tc { check(true, "转发端口可连接") } else { check(false, "转发端口可连接") }
            let p = await ProbeService.probe(port: 23457, scheme: "http", wantHttp: true)
            check(p.web && p.title == "FileBrowser", "HTTP 探测识别网页 FileBrowser (status=" + String(p.status) + ", title=" + p.title + ")")
            let raw = Tunnel(id: "t2", hostId: host.id, rp: 13300, lp: 23458, rhost: "", lan: false, retryEnabled: true)
            let f2 = await svc.addForward(host: host, tunnel: raw, socketPath: sock)
            if case .success = f2 {
                let pr = await ProbeService.probe(port: 23458, scheme: "http", wantHttp: true)
                check(!pr.web && pr.alive, "非网页端口识别为非网页服务")
                let lr = await ProbeService.probe(port: 23458, scheme: "http", wantHttp: false)
                check(lr.alive && !lr.web, "轻量 TCP 心跳")
                svc.cancelForward(host: host, tunnel: raw, socketPath: sock)
            } else {
                check(false, "启动非网页转发")
            }
            svc.cancelForward(host: host, tunnel: t, socketPath: sock)
        }
        proc.terminate()
    }
    let badRes = await svc.startControl(host: host, password: "wrong", privateKey: nil, socketPath: "/tmp/dm-it-bad-" + String(getpid()) + ".sock")
    switch badRes {
    case .success:
        check(false, "错误密码应失败")
    case .failure(let e):
        check(e.message == "密码认证失败，请检查用户名和密码", "错误密码提示: " + e.message)
    }
}

func freeLocalPort() -> Int {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return 0 }
    defer { close(fd) }
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    let rc = withUnsafePointer(to: &addr) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
            bind(fd, sp, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    guard rc == 0 else { return 0 }
    var out = sockaddr_in()
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let rc2 = withUnsafeMutablePointer(to: &out) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
            getsockname(fd, sp, &len)
        }
    }
    guard rc2 == 0 else { return 0 }
    return Int(UInt16(bigEndian: out.sin_port))
}

func startTestHTTPServer(response: String?, stall: TimeInterval = 0) -> Int? {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    let rc = withUnsafePointer(to: &addr) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
            bind(fd, sp, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    guard rc == 0, listen(fd, 4) == 0 else { close(fd); return nil }
    var out = sockaddr_in()
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let rc2 = withUnsafeMutablePointer(to: &out) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
            getsockname(fd, sp, &len)
        }
    }
    guard rc2 == 0 else { close(fd); return nil }
    let port = Int(UInt16(bigEndian: out.sin_port))
    DispatchQueue.global().async {
        while true {
            let c = accept(fd, nil, nil)
            if c < 0 { break }
            var buf = [UInt8](repeating: 0, count: 1024)
            let n = read(c, &buf, buf.count)
            if n <= 0 {
                close(c)
                continue
            }
            if let response {
                let bytes = Array(response.utf8)
                _ = bytes.withUnsafeBytes { write(c, $0.baseAddress, bytes.count) }
            } else if stall > 0 {
                Thread.sleep(forTimeInterval: stall)
            }
            close(c)
            break
        }
        close(fd)
    }
    return port
}

@MainActor
func testWeakNetwork() async {
    section("weak network")
    check(ProbeService.tcpTimeout == 5.0 && ProbeService.httpTimeout == 6.0, "ProbeService TCP/HTTP 超时 5s/6s")
    check(ProbeService.httpsRequestTimeout == 8.0 && ProbeService.httpsResourceTimeout == 10.0, "ProbeService HTTPS 超时 8s/10s")
    let legacy = ProbeResult(alive: true, web: false, scheme: "http", title: "", status: 0, latencyMs: 1, error: "")
    check(!legacy.timedOut && legacy.webConclusive, "ProbeResult 默认 timedOut=false webConclusive=true")

    section("probe failure tolerance")
    check(ProbeService.maxConsecutiveFailures == 3, "连续失败阈值 3")
    var tracker = ProbeFailureTracker()
    check(tracker.recordFailure("t1") == 1 && !tracker.shouldDisconnect("t1"), "连续失败 1 次不断开")
    check(tracker.recordFailure("t1") == 2 && !tracker.shouldDisconnect("t1"), "连续失败 2 次不断开")
    check(tracker.recordFailure("t1") == 3 && tracker.shouldDisconnect("t1"), "连续失败 3 次断开")
    tracker.recordSuccess("t1")
    check(tracker.consecutiveFailures("t1") == 0 && !tracker.shouldDisconnect("t1"), "成功一次清零")
    _ = tracker.recordFailure("t1")
    check(!tracker.shouldDisconnect("t1"), "清零后重新计数")
    let f2 = tracker.recordFailure("t2")
    check(f2 == 1 && !tracker.shouldDisconnect("t2") && tracker.consecutiveFailures("t1") == 1, "每条隧道计数独立")
    tracker.reset("t1")
    check(tracker.consecutiveFailures("t1") == 0, "reset 清除隧道计数")

    section("probe offline classification")
    let unusedPort = freeLocalPort()
    check(unusedPort > 0, "分配空闲本地端口")
    let refused = await ProbeService.probe(port: unusedPort, scheme: "http", wantHttp: true, tcpTimeout: 0.5, httpTimeout: 0.5)
    check(!refused.alive && !refused.timedOut && refused.webConclusive && refused.error == "无法连接本地端口", "本地端口拒绝连接为明确失败")

    if let stalledPort = startTestHTTPServer(response: nil, stall: 1.2) {
        let slow = await ProbeService.probe(port: stalledPort, scheme: "http", wantHttp: true, tcpTimeout: 1.0, httpTimeout: 0.3)
        check(slow.alive && !slow.web && slow.timedOut && !slow.webConclusive, "HTTP 响应超时标记 timedOut 且结论不明确")
    } else {
        check(false, "启动本地超时测试服务")
    }

    if let nonHTTPPort = startTestHTTPServer(response: "SSH-2.0-OpenSSH\r\n", stall: 0) {
        let nonHTTP = await ProbeService.probe(port: nonHTTPPort, scheme: "http", wantHttp: true, tcpTimeout: 1.0, httpTimeout: 1.0)
        check(nonHTTP.alive && !nonHTTP.web && !nonHTTP.timedOut && nonHTTP.webConclusive, "非 HTTP 响应为明确非网页结论")
    } else {
        check(false, "启动本地非 HTTP 测试服务")
    }

    if let webPort = startTestHTTPServer(response: "HTTP/1.1 200 OK\r\nContent-Length: 38\r\nConnection: close\r\n\r\n<html><title>FileBrowser</title></html>", stall: 0) {
        let web = await ProbeService.probe(port: webPort, scheme: "http", wantHttp: true, tcpTimeout: 1.0, httpTimeout: 1.0)
        check(web.alive && web.web && web.title == "FileBrowser" && web.webConclusive && !web.timedOut, "HTTP 网页探测正常识别标题")
    } else {
        check(false, "启动本地 HTTP 测试服务")
    }

    section("network change debounce")
    let stateDir = tempDir("weaknet-state")
    let sshDir = tempDir("weaknet-ssh")
    defer {
        try? FileManager.default.removeItem(at: stateDir)
        try? FileManager.default.removeItem(at: sshDir)
    }
    let core = AppCore(directory: stateDir, secrets: MemorySecretStore(), sshDirectory: sshDir)
    let host = Host(id: "h1", name: "n", addr: "127.0.0.1", port: 1, user: "u", auth: "password")
    var upT = Tunnel(id: "up1", hostId: "h1", rp: 13300, lp: freeLocalPort(), lan: false, retryEnabled: false)
    upT.status = "up"
    upT.probe = "done"
    upT.hb = 7
    var downT = Tunnel(id: "down1", hostId: "h1", rp: 13300, lp: freeLocalPort(), lan: false, retryEnabled: true)
    downT.status = "down"
    downT.retryIn = 8
    downT.retries = 2
    core.hosts = [host]
    core.tunnels = [upT, downT]

    core.handleNetworkChange(available: false, graceSeconds: 1.0)
    try? await Task.sleep(nanoseconds: 150_000_000)
    check(core.tunnel("up1")?.status == "up", "网络断开宽限期内不拆 up 隧道")
    core.handleNetworkChange(available: true, graceSeconds: 1.0)
    check(core.tunnel("up1")?.hb == 0 && core.probing.contains("up1"), "网络恢复立即探测 up 隧道 (hb=0)")
    check(core.tunnel("down1")?.retryIn == 0, "网络恢复立即重置 down+retry 隧道 retryIn=0")
    try? await Task.sleep(nanoseconds: 600_000_000)
    check(core.tunnel("up1")?.status == "up", "宽限期内恢复后不拆连接")
    core.busy.insert("down1")
    core.tunnels[1].retryIn = 8
    core.handleNetworkChange(available: true, graceSeconds: 0.1)
    check(core.tunnel("down1")?.retryIn == 8, "busy 隧道网络恢复不重复触发重连")
    core.busy.remove("down1")
    core.handleNetworkChange(available: false, graceSeconds: 0.15)
    try? await Task.sleep(nanoseconds: 350_000_000)
    check(core.tunnel("up1")?.status == "down" && core.tunnel("up1")?.lastError == "网络已断开", "宽限期后仍不可用执行清理")
}

@MainActor
func testNewFeatures() async {
    section("ssh paste parser")
    func parseErr(_ s: String) -> String? {
        if case .failure(let e) = SSHPaste.parse(s) { return e.message }
        return nil
    }
    check(parseErr("") == SSHPaste.usageMessage, "空输入报用法提示")
    check(parseErr("curl http://x") == SSHPaste.usageMessage, "非 ssh 命令报用法提示")
    check(parseErr("ssh -R 8080:127.0.0.1:80 user@host") == SSHPaste.localOnlyMessage, "-R 报仅支持 -L")
    check(parseErr("ssh -D 1080 user@host") == SSHPaste.localOnlyMessage, "-D 报仅支持 -L")
    check(parseErr("ssh -L 70000:127.0.0.1:3306 user@host") != nil, "端口越界报错")
    check(parseErr("ssh -L 0:127.0.0.1:3306 user@host") != nil, "端口 0 报错")
    check(parseErr("ssh -L 3306:bad host:3306 user@host") != nil, "非法 rhost 报错")

    let p1 = SSHPaste.parse("ssh -L 3306:127.0.0.1:3306 user@host")
    if case .success(let c) = p1 {
        check(c.lp == 3306 && c.rp == 3306 && c.rhost == "" && c.lan == false, "基础 -L 解析，127.0.0.1 留空")
        check(c.targetUser == "user" && c.targetHost == "host", "识别目标 user@host")
    } else { check(false, "基础 -L 应解析成功") }

    let p2 = SSHPaste.parse("/usr/bin/ssh -N -f -C -q -L3307:localhost:5432 -p 2222 -i ~/.ssh/id_rsa -o ServerAliveInterval=30 -l tester db.example.com:2222")
    if case .success(let c) = p2 {
        check(c.lp == 3307 && c.rp == 5432 && c.rhost == "", "连写 -L 与 localhost 处理")
        check(c.targetUser == "tester" && c.targetHost == "db.example.com" && c.targetPort == 2222, "跳过 -p/-i/-o 并解析 -l 与目标端口")
    } else { check(false, "带路径前缀与开关的命令应解析成功") }

    let p3 = SSHPaste.parse("ssh -L 0.0.0.0:8080:10.0.0.5:80 -L 9090:127.0.0.1:90 host")
    if case .success(let c) = p3 {
        check(c.lan == true && c.lp == 8080 && c.rp == 80 && c.rhost == "10.0.0.5", "bind 0.0.0.0 开启局域网")
        check(c.warning == "检测到多个 -L，已使用第一条", "多条 -L 使用第一条并提示")
    } else { check(false, "多条 -L 应解析成功") }

    if case .success(let c) = SSHPaste.parse("ssh -L 5432:127.0.0.1:5432 -L 1:127.0.0.1:1 host") {
        check(c.lp == 5432 && c.warning != nil, "多条 -L 取第一条端口")
    } else { check(false, "多条 -L 应成功") }

    let resp = SSHPaste.response("ssh -L 8080:mysql.internal:3306 host")
    check(resp.ok && resp.lp == 8080 && resp.rp == 3306 && resp.rhost == "mysql.internal" && resp.lan == false, "SSHPasteResponse 字段映射")

    section("traffic sample parser")
    let sample = """
    time            interface       bytes_in       bytes_out
    ssh.1234         en0             1024           2048
    """
    let tb = TrafficSample.parseNettop(sample, pid: 1234)
    check(tb?.sent == 2048 && tb?.read == 1024, "nettop 解析 bytes_out→sent, bytes_in→read")
    check(TrafficSample.parseNettop("time bytes_in bytes_out\n", pid: 1234) == nil, "无数据行返回 nil")
    check(TrafficSample.parseNettop("ssh.999\t10\t20\n", pid: 1234) == nil, "pid 不匹配返回 nil")

    section("idle minutes + legacy state compatibility")
    check(DMValidation.normalizeIdleMinutes(0) == 0 && DMValidation.normalizeIdleMinutes(-3) == 0, "idleMinutes 0/负数归一化为 0")
    check(DMValidation.normalizeIdleMinutes(30) == 30 && DMValidation.normalizeIdleMinutes(1440) == 1440, "idleMinutes 1...1440 保留")
    check(DMValidation.normalizeIdleMinutes(1441) == 0, "idleMinutes 超上限归一化为 0")

    let legacySettings = #"{"themeMode":"dark","hbSeconds":30,"defaultLan":true,"autoReconnect":false}"#.data(using: .utf8)!
    let decSettings = try? JSONDecoder().decode(Settings.self, from: legacySettings)
    check(decSettings?.idleMinutes == 0 && decSettings?.themeMode == "dark", "旧 settings JSON 缺 idleMinutes 兼容解码为 0")
    let badSettings = #"{"idleMinutes":99999}"#.data(using: .utf8)!
    check((try? JSONDecoder().decode(Settings.self, from: badSettings))?.idleMinutes == 0, "非法 idleMinutes 解码归一化为 0")

    let legacyState = try? JSONEncoder().encode(PersistedState(hosts: [], tunnels: [], keys: [], settings: Settings()))
    var oldObj = (try? JSONSerialization.jsonObject(with: legacyState ?? Data())) as? [String: Any] ?? [:]
    oldObj.removeValue(forKey: "hosts")
    var oldSettings = oldObj["settings"] as? [String: Any] ?? [:]
    oldSettings.removeValue(forKey: "idleMinutes")
    oldObj["settings"] = oldSettings
    let oldData = try? JSONSerialization.data(withJSONObject: oldObj)
    let decState = oldData.flatMap { try? JSONDecoder().decode(PersistedState.self, from: $0) }
    check(decState != nil && decState?.settings.idleMinutes == 0, "旧 state.json 缺 idleMinutes 兼容")

    let stateDir = tempDir("feat")
    defer { try? FileManager.default.removeItem(at: stateDir) }
    let core = AppCore(directory: stateDir, secrets: MemorySecretStore(), sshDirectory: tempDir("featssh"))
    core.hosts = [Host(id: "h1", name: "n", addr: "127.0.0.1", port: 22, user: "u", auth: "password")]
    var t = Tunnel(id: "t1", hostId: "h1", rp: 3306, lp: 3306, lan: false, retryEnabled: false)
    t.status = "up"
    core.tunnels = [t]
    core.setIdleMinutes(30)
    check(core.settings.idleMinutes == 30, "setIdleMinutes 写入 30")
    core.setIdleMinutes(9999)
    check(core.settings.idleMinutes == 0, "setIdleMinutes 非法值归一化为 0")
    core.setIdleMinutes(30)
    core.logEvent("t1", "启动成功")
    core.logEvent("t1", "已停止")
    check(core.eventLog["t1"]?.count == 2 && core.eventLog["t1"]?.first?.text == "启动成功", "事件日志记录顺序")
    check(core.eventLog["t1"]?.first?.time.count == 8, "事件时间 HH:mm:ss 格式")
    for i in 0..<60 { core.logEvent("t1", "事件 \(i)") }
    check(core.eventLog["t1"]?.count == 50, "事件日志环形缓冲最多 50 条")
    check(core.eventLog["t1"]?.last?.text == "事件 59", "事件日志保留最新 50 条")
    let snap = core.snapshot()
    let snapData = try? JSONEncoder().encode(snap)
    let snapDec = snapData.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    check(snapDec != nil && snapDec?.settings.idleMinutes == 30, "Snapshot 编码解码含 idleMinutes")
    check(snapDec?.events["t1"]?.count == 50, "Snapshot 编码解码含 events")
    check(snapDec?.sessions.count == 0, "无控制会话时 sessions 为空")
    check(snapDec?.meta.version == core.version && core.version == "1.2.2", "Snapshot meta.version 为当前版本 1.2.2")
    core.deleteTunnel("t1")
    check(core.eventLog["t1"] == nil, "删除隧道清理事件日志")
}

@MainActor
func testIntranetAndTunnelName() async {
    section("intranet probe contract")
    check(ProbeService.intranetTcpTimeout == 5.0 && ProbeService.intranetHttpTimeout == 6.0 && ProbeService.intranetHttpsRequestTimeout == 8.0,
          "内网探测超时 5/6/8 秒")
    check(ProbeService.intranetErrConnect == "无法连接该地址，请检查 IP 和端口" &&
          ProbeService.intranetErrTimeout == "探测超时，请检查 IP 和端口" &&
          ProbeService.intranetErrNotWeb == "该地址不是网页服务，无法创建",
          "内网探测失败文案符合契约")
    section("tunnel name model")
    let named = Tunnel(id: "t1", hostId: "h1", rp: 8080, lp: 18080, name: "web")
    let namedData = try? JSONEncoder().encode(named)
    let namedDec = namedData.flatMap { try? JSONDecoder().decode(Tunnel.self, from: $0) }
    check(namedDec?.name == "web" && namedDec?.rp == 8080 && namedDec?.lp == 18080, "Tunnel.name 编码解码往返")
    let namedObj = namedData.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    check(namedObj?["name"] as? String == "web", "Tunnel JSON key name")
    let legacyTunnel = #"{"id":"t_old","hostId":"h1","rp":80,"lp":8080}"#.data(using: .utf8)!
    let legacyTunnelDec = try? JSONDecoder().decode(Tunnel.self, from: legacyTunnel)
    check(legacyTunnelDec?.name == "" && legacyTunnelDec?.id == "t_old" && legacyTunnelDec?.rp == 80, "旧 Tunnel JSON 缺 name 解码为空串")

    section("intranet settings and models")
    let onSettings = Settings(intranetEnabled: true)
    let onData = try? JSONEncoder().encode(onSettings)
    let onDec = onData.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    check(onDec?.intranetEnabled == true, "settings.intranetEnabled 编解码为 true")
    let legacySettings = #"{"themeMode":"light","hbSeconds":10}"#.data(using: .utf8)!
    let legacySettingsDec = try? JSONDecoder().decode(Settings.self, from: legacySettings)
    check(legacySettingsDec?.intranetEnabled == false, "旧 settings JSON 缺 intranetEnabled 默认为 false")

    let svc = IntranetService(id: "i_abc", host: "192.168.1.10", port: 8080, scheme: "https", title: "NAS 管理")
    let svcData = try? JSONEncoder().encode(svc)
    let svcDec = svcData.flatMap { try? JSONDecoder().decode(IntranetService.self, from: $0) }
    check(svcDec == svc, "IntranetService 字段编码解码往返")
    let svcObj = svcData.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    check(svcObj?["id"] as? String == "i_abc" && svcObj?["host"] as? String == "192.168.1.10" &&
          svcObj?["port"] as? Int == 8080 && svcObj?["scheme"] as? String == "https" &&
          svcObj?["title"] as? String == "NAS 管理", "IntranetService JSON 字段名 camelCase")

    let stateDir = tempDir("intranet-state")
    let sshDir = tempDir("intranet-ssh")
    defer {
        try? FileManager.default.removeItem(at: stateDir)
        try? FileManager.default.removeItem(at: sshDir)
    }
    let store = StateStore(directory: stateDir)
    let persistedTunnel = Tunnel(id: "t1", hostId: "h1", rp: 8080, lp: 18080, name: "web")
    store.save(PersistedState(hosts: [], tunnels: [persistedTunnel], keys: [],
                              settings: Settings(intranetEnabled: true), intranet: [svc]))
    let loaded = store.load()
    check(loaded?.tunnels.first?.name == "web", "Tunnel.name 持久化到 state.json")
    check(loaded?.settings.intranetEnabled == true, "settings.intranetEnabled 持久化")
    check(loaded?.intranet == [svc], "intranet 持久化到 state.json 根")
    let stateText = (try? String(contentsOf: store.stateURL, encoding: .utf8)) ?? ""
    check(stateText.contains("\"intranet\"") && stateText.contains("\"name\" : \"web\""), "state.json 含 intranet 与 tunnel name 键")
    var oldStateObj = (try? JSONSerialization.jsonObject(with: Data(stateText.utf8))) as? [String: Any] ?? [:]
    oldStateObj.removeValue(forKey: "intranet")
    var oldTunnelArr = oldStateObj["tunnels"] as? [[String: Any]] ?? []
    if !oldTunnelArr.isEmpty {
        oldTunnelArr[0].removeValue(forKey: "name")
        oldStateObj["tunnels"] = oldTunnelArr
    }
    var oldSettingsObj = oldStateObj["settings"] as? [String: Any] ?? [:]
    oldSettingsObj.removeValue(forKey: "intranetEnabled")
    oldStateObj["settings"] = oldSettingsObj
    let oldStateData = try? JSONSerialization.data(withJSONObject: oldStateObj)
    let oldDec = oldStateData.flatMap { try? JSONDecoder().decode(PersistedState.self, from: $0) }
    check(oldDec != nil && oldDec?.intranet.isEmpty == true && oldDec?.tunnels.first?.name == "" && oldDec?.settings.intranetEnabled == false,
          "旧 state.json 缺 intranet/name/intranetEnabled 兼容")

    section("intranet core behavior")
    let coreStateDir = tempDir("intranet-core-state")
    let coreSshDir = tempDir("intranet-core-ssh")
    defer {
        try? FileManager.default.removeItem(at: coreStateDir)
        try? FileManager.default.removeItem(at: coreSshDir)
    }
    let core = AppCore(directory: coreStateDir, secrets: MemorySecretStore(), sshDirectory: coreSshDir)
    core.hosts = [Host(id: "h1", name: "n", addr: "127.0.0.1", port: 22, user: "u", auth: "password")]
    core.tunnels = [Tunnel(id: "t1", hostId: "h1", rp: 3306, lp: 3306)]
    core.renameTunnel(id: "t1", name: "  mysql  ")
    check(core.tunnel("t1")?.name == "mysql", "renameTunnel trim 后保存")
    let reloaded = AppCore(directory: coreStateDir, secrets: MemorySecretStore(), sshDirectory: coreSshDir)
    check(reloaded.tunnel("t1")?.name == "mysql", "renameTunnel 持久化并刷新状态")
    core.renameTunnel(id: "t1", name: "")
    check(core.tunnel("t1")?.name == "", "renameTunnel 允许空串清空名字")
    core.renameTunnel(id: "t1", name: "db")
    core.setIntranetEnabled(true)
    check(core.settings.intranetEnabled == true, "setIntranetEnabled(true) 写入设置")
    let reloaded2 = AppCore(directory: coreStateDir, secrets: MemorySecretStore(), sshDirectory: coreSshDir)
    check(reloaded2.settings.intranetEnabled == true, "setIntranetEnabled 持久化")
    let snap = core.snapshot()
    let snapDec = (try? JSONEncoder().encode(snap)).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    check(snapDec?.settings.intranetEnabled == true && snapDec?.intranet.isEmpty == true && snapDec?.tunnels.first?.name == "db",
          "Snapshot 含 intranetEnabled / intranet / tunnel name")

    var lastError: String?
    var lastOkId: String?
    core.onEvent = { ev in
        if case .intranetAdded(let ok, let id, let error) = ev {
            if ok { lastOkId = id } else { lastError = error }
        }
    }
    core.renameTunnel(id: "t1", name: "db")
    await core.addIntranet(host: "   ", port: 80)
    check(lastError == "请填写远程主机 IP", "addIntranet 空 host 提示")
    lastError = nil
    await core.addIntranet(host: "http://192.168.1.10", port: 80)
    check(lastError == "请输入有效的 IP 或域名", "addIntranet 含协议 host 提示")
    lastError = nil
    await core.addIntranet(host: "192.168.1.10:8080", port: 80)
    check(lastError == "请输入有效的 IP 或域名", "addIntranet 带端口 host 提示")
    lastError = nil
    await core.addIntranet(host: "192.168.1.10", port: 70000)
    check(lastError == "端口需为 1 到 65535 之间的整数", "addIntranet 端口越界提示")
    lastError = nil

    if let webPort = startTestHTTPServer(response: "HTTP/1.1 200 OK\r\nContent-Length: 38\r\nConnection: close\r\n\r\n<html><title>FileBrowser</title></html>", stall: 0) {
        lastOkId = nil
        await core.addIntranet(host: "127.0.0.1", port: webPort)
        let saved = core.intranet.first(where: { $0.port == webPort })
        check(saved != nil && saved?.host == "127.0.0.1" && saved?.scheme == "http" && saved?.title == "FileBrowser",
              "addIntranet 直接 HTTP 探测网页服务并保存 title/scheme")
        check(saved?.id.hasPrefix("i") == true && lastOkId == saved?.id, "addIntranet 生成 i 前缀 id 并通过事件返回")
        lastError = nil
        await core.addIntranet(host: "127.0.0.1", port: webPort)
        check(lastError == "该内网地址已存在", "addIntranet 重复地址提示")
        let persistedAgain = AppCore(directory: coreStateDir, secrets: MemorySecretStore(), sshDirectory: coreSshDir)
        check(persistedAgain.intranet.first?.id == saved?.id && persistedAgain.intranet.first?.title == "FileBrowser" &&
              persistedAgain.intranet.first?.scheme == "http", "addIntranet 持久化到 state.json")
        // setIntranetEnabled(false) 不删除内网数据
        core.setIntranetEnabled(false)
        check(core.settings.intranetEnabled == false && core.intranet.count == 1, "setIntranetEnabled(false) 保留内网数据")
        let disabledReload = AppCore(directory: coreStateDir, secrets: MemorySecretStore(), sshDirectory: coreSshDir)
        check(disabledReload.settings.intranetEnabled == false && disabledReload.intranet.count == 1, "关闭内网模式后数据保留")
        core.deleteIntranet(saved?.id ?? "")
        check(core.intranet.isEmpty, "deleteIntranet 删除条目")
        let deletedReload = AppCore(directory: coreStateDir, secrets: MemorySecretStore(), sshDirectory: coreSshDir)
        check(deletedReload.intranet.isEmpty, "deleteIntranet 持久化删除")
    } else {
        check(false, "启动本地 HTTP 测试服务")
    }

    if let rawPort = startTestHTTPServer(response: "SSH-2.0-OpenSSH\r\n", stall: 0) {
        lastError = nil
        await core.addIntranet(host: "127.0.0.1", port: rawPort)
        check(lastError == "该地址不是网页服务，无法创建", "非 HTTP 响应判定不是网页服务")
        check(core.intranet.isEmpty, "非网页服务不保存")
        lastError = nil
    } else {
        check(false, "启动本地非 HTTP 测试服务")
    }

    if let errPort = startTestHTTPServer(response: "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", stall: 0) {
        let r404 = await ProbeService.probeIntranet(host: "127.0.0.1", port: errPort)
        check(r404.ok && r404.scheme == "http" && r404.title == "网页服务", "404 响应也算网页服务，title 兜底「网页服务」")
    } else {
        check(false, "启动本地 404 测试服务")
    }

    let unusedPort = freeLocalPort()
    lastError = nil
    await core.addIntranet(host: "127.0.0.1", port: unusedPort)
    check(lastError == "无法连接该地址，请检查 IP 和端口", "无法连接地址提示")

    section("save new host")
    let hostStateDir = tempDir("save-new-host")
    let hostSshDir = tempDir("save-new-host-ssh")
    defer {
        try? FileManager.default.removeItem(at: hostStateDir)
        try? FileManager.default.removeItem(at: hostSshDir)
    }
    let hostCore = AppCore(directory: hostStateDir, secrets: MemorySecretStore(), sshDirectory: hostSshDir)
    var savedEvents: [(Bool, String?, Bool)] = []
    hostCore.onEvent = { ev in
        if case .hostSaved(let ok, let error, let editing) = ev { savedEvents.append((ok, error, editing)) }
    }
    await hostCore.saveNewHost(HostFormData(name: " 预发机 ", addr: " 10.0.0.9 ", port: 2222, user: " deploy ",
                                            auth: "password", password: "supersecret", keyId: ""))
    check(hostCore.hosts.count == 1 && hostCore.hosts.first?.name == "预发机" && hostCore.hosts.first?.addr == "10.0.0.9" &&
          hostCore.hosts.first?.user == "deploy" && hostCore.hosts.first?.up == false, "saveNewHost 仅保存主机且不自动连接")
    check(savedEvents.last?.0 == true && savedEvents.last?.2 == false, "saveNewHost 回 hostSaved 事件")
    check(hostCore.hostPassword(hostCore.hosts.first?.id ?? "") == "supersecret", "saveNewHost 密码写入 SecretStore")
    let hostStateText = (try? String(contentsOf: hostCore.store.stateURL, encoding: .utf8)) ?? ""
    check(!hostStateText.contains("supersecret"), "saveNewHost 后 state.json 不含明文密码")
    savedEvents.removeAll()
    await hostCore.saveNewHost(HostFormData(name: "重复", addr: "10.0.0.9", port: 2222, user: "deploy",
                                            auth: "password", password: "x", keyId: ""))
    check(savedEvents.last?.0 == false && savedEvents.last?.1 == "已存在相同主机" && hostCore.hosts.count == 1, "saveNewHost 重复主机拒绝")
    savedEvents.removeAll()
    let editForm = HostFormData(editingId: hostCore.hosts.first?.id, name: "预发机2", addr: "10.0.0.9", port: 2222,
                                user: "deploy", auth: "password", password: "supersecret", keyId: "")
    await hostCore.saveHostEdit(editForm)
    check(savedEvents.last?.0 == true && savedEvents.last?.2 == true && hostCore.hosts.first?.name == "预发机2", "saveHostEdit 回 hostSaved(editing:true) 事件")
    hostCore.renameTunnel(id: "nope", name: "x")
    check(hostCore.tunnel("nope") == nil, "未知隧道 renameTunnel 安全忽略")
}

@MainActor
func testIntranetSync() async {
    section("intranet sync subnet derivation")
    check(IntranetSync.isScannableIPv4("192.168.1.5"), "正常内网 IPv4 可扫描")
    check(IntranetSync.subnet24(forIPv4: "192.168.1.77") == "192.168.1.0/24", "所在 /24 推导")
    check(IntranetSync.subnet24(forIPv4: "127.0.0.1") == nil, "127/8 排除")
    check(IntranetSync.subnet24(forIPv4: "169.254.10.2") == nil, "169.254/16 排除")
    check(IntranetSync.subnet24(forIPv4: "0.1.2.3") == nil, "0/8 排除")
    check(IntranetSync.subnet24(forIPv4: "224.0.0.1") == nil, "组播地址排除")
    check(IntranetSync.subnet24(forIPv4: "255.255.255.255") == nil, "广播地址排除")
    check(IntranetSync.subnet24(forIPv4: "not-an-ip") == nil, "非法 IPv4 排除")
    let derived = IntranetSync.scanSubnets(fromIPv4s: [
        "192.168.2.5", "10.0.0.5", "10.0.0.200", "192.168.10.9", "172.16.3.4",
        "127.0.0.1", "169.254.1.1", "0.0.0.0", "224.0.0.1", "255.255.255.255"
    ])
    check(derived == ["10.0.0.0/24", "172.16.3.0/24", "192.168.10.0/24", "192.168.2.0/24"],
          "网段过滤+去重+字符串排序: " + derived.joined(separator: ","))
    let many = (1...12).map { "10.0.\($0).5" }
    let limited = IntranetSync.scanSubnets(fromIPv4s: many)
    check(limited.count == 8 && limited == limited.sorted(), "网段去重排序后最多取 8 个 (got=\(limited.count))")
    let targets = IntranetSync.targetsForSubnets(["10.0.0.0/24"], includeIPs: ["10.0.0.5"])
    check(targets.count == 254 && targets.first == "10.0.0.1" && targets.last == "10.0.0.254", "每个 /24 扫描 a.b.c.1–254")
    check(targets.contains("10.0.0.5"), "扫描范围包含本机 IP")

    section("intranet sync trusted hosts and ssh ports")
    let hNoFp = Host(id: "h0", name: "无指纹", addr: "10.0.0.2", port: 22, user: "u", auth: "password", hostKeyFingerprint: "   ")
    let hA = Host(id: "ha", name: "NAS", addr: "10.0.1.5", port: 2222, user: "u", auth: "password", hostKeyFingerprint: "SHA256:AAA")
    let hB = Host(id: "hb", name: "Web", addr: "10.0.1.6", port: 2222, user: "u", auth: "password", hostKeyFingerprint: "SHA256:BBB")
    let hC = Host(id: "hc", name: "Alt", addr: "10.0.1.7", port: 2200, user: "u", auth: "password", hostKeyFingerprint: " SHA256:CCC ")
    check(IntranetSync.trustedHosts([hNoFp, hA, hB, hC]).map { $0.id } == ["ha", "hb", "hc"],
          "trustedHosts 要求 trim 后指纹非空并保持主机顺序")
    check(IntranetSync.sshPorts(for: [hNoFp, hA, hB, hC]) == [22, 2222, 2200], "SSH 端口固定含 22 并按主机顺序去重")
    let hBadPort = Host(id: "hx", name: "x", addr: "10.0.1.8", port: 70000, user: "u", auth: "password", hostKeyFingerprint: "SHA256:X")
    check(IntranetSync.sshPorts(for: [hA, hBadPort]) == [22, 2222], "SSH 端口过滤非法端口")
    let manyPortHosts = (0..<20).map { Host(id: "hp\($0)", name: "h\($0)", addr: "10.1.0.\($0 + 1)", port: 2000 + $0, user: "u", auth: "password", hostKeyFingerprint: "fp\($0)") }
    let cappedPorts = IntranetSync.sshPorts(for: manyPortHosts)
    check(cappedPorts.count == 16 && cappedPorts.first == 22 && cappedPorts.last == 2014, "SSH 端口最多取前 16 个且含 22")

    section("intranet sync ssh-keyscan parse")
    let scanText = [
        "# 10.0.0.5:2222 SSH-2.0-OpenSSH_9.6",
        "",
        "[10.0.0.5]:2222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITESTKEY1",
        "[10.0.0.6]:2222 ssh-rsa AAAAB3NzaC1yc2EAAAATESTKEY2",
        "10.0.0.7 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITESTKEY3",
        "[10.0.0.8]:2222 ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAITESTKEY4",
        "bad line",
        "[10.0.0.9]:2222 ssh-ed25519"
    ].joined(separator: "\n")
    let parsed = IntranetSync.parseKeyscanOutput(scanText, defaultPort: 2222)
    check(parsed.count == 4, "ssh-keyscan 输出解析 4 条 (got=\(parsed.count))")
    check(parsed[0].ip == "10.0.0.5" && parsed[0].port == 2222 && parsed[0].keyType == "ssh-ed25519" && parsed[0].keyData == "AAAAC3NzaC1lZDI1NTE5AAAAITESTKEY1",
          "解析 [ip]:port 形式 host token")
    check(parsed[1].ip == "10.0.0.6" && parsed[1].port == 2222 && parsed[1].keyType == "ssh-rsa", "解析 [ip]:port 的 rsa 行")
    check(parsed[2].ip == "10.0.0.7" && parsed[2].port == 2222, "裸 ip host token 使用默认端口")
    check(parsed[3].ip == "10.0.0.8" && parsed[3].keyType == "ecdsa-sha2-nistp256", "解析 ecdsa 行")
    let p22 = IntranetSync.parseKeyscanOutput("10.0.0.9 ssh-ed25519 KEY22", defaultPort: 22)
    check(p22.count == 1 && p22[0].ip == "10.0.0.9" && p22[0].port == 22, "22 端口裸 ip 解析")

    section("intranet sync fingerprint match")
    let blobA = Data("host-key-blob-A".utf8)
    let blobB = Data("host-key-blob-B".utf8)
    let b64A = blobA.base64EncodedString()
    let b64B = blobB.base64EncodedString()
    let fpA = IntranetSync.fingerprint(keyDataBase64: b64A) ?? ""
    let fpB = IntranetSync.fingerprint(keyDataBase64: b64B) ?? ""
    let expectedA = "SHA256:" + Data(SHA256.hash(data: blobA)).base64EncodedString().replacingOccurrences(of: "=", with: "")
    check(fpA == expectedA && fpA.hasPrefix("SHA256:") && !fpA.contains("="), "指纹 = SHA256: + 无填充 Base64(SHA256(raw blob))")
    let hostsM = [
        Host(id: "hA", name: "NAS", addr: "10.0.1.5", port: 2222, user: "u", auth: "password", hostKeyFingerprint: fpA),
        Host(id: "hEmpty", name: "无指纹", addr: "10.0.1.9", port: 22, user: "u", auth: "password", hostKeyFingerprint: ""),
        Host(id: "hB", name: "Web", addr: "10.0.1.6", port: 2222, user: "u", auth: "password", hostKeyFingerprint: fpB),
        Host(id: "hPadded", name: "Padded", addr: "10.0.1.8", port: 22, user: "u", auth: "password", hostKeyFingerprint: "  " + fpA + "  ")
    ]
    let found = [
        IntranetFoundKey(ip: "10.0.0.10", port: 2222, keyType: "ssh-ed25519", keyData: b64A, fingerprint: fpA),
        IntranetFoundKey(ip: "10.0.0.100", port: 2222, keyType: "ssh-ed25519", keyData: b64A, fingerprint: fpA),
        IntranetFoundKey(ip: "10.0.0.9", port: 2222, keyType: "ssh-ed25519", keyData: b64A, fingerprint: fpA),
        IntranetFoundKey(ip: "10.0.0.20", port: 2222, keyType: "ssh-rsa", keyData: b64B, fingerprint: fpB)
    ]
    let matches = IntranetSync.matchHosts(hosts: hostsM, found: found)
    check(matches.map { $0.hostId } == ["hA", "hB", "hPadded"], "按已保存主机顺序匹配（无指纹主机不匹配）")
    check(matches[0].ip == "10.0.0.9", "同一主机多 IP 取数值最小 IP（10.0.0.9 < 10.0.0.10 < 10.0.0.100）")
    check(matches[0].hostName == "NAS" && matches[1].ip == "10.0.0.20", "匹配项含 hostId/hostName/ip")
    check(matches[2].ip == "10.0.0.9", "已保存指纹 trim 后参与匹配")
    check(IntranetSync.matchHosts(hosts: hostsM, found: []).isEmpty, "未发现指纹时无匹配")

    section("intranet sync target host and dedupe")
    let hostH = Host(id: "H", name: "NAS", addr: "NAS.local", port: 22, user: "u", auth: "password", hostKeyFingerprint: fpA)
    let tEmpty = Tunnel(id: "t1", hostId: "H", rp: 8080, lp: 18080, rhost: "")
    let tLoop = Tunnel(id: "t2", hostId: "H", rp: 8080, lp: 18081, rhost: " 127.0.0.1 ")
    let tLocal = Tunnel(id: "t3", hostId: "H", rp: 8080, lp: 18082, rhost: "LOCALHOST")
    let tAddr = Tunnel(id: "t4", hostId: "H", rp: 8081, lp: 18083, rhost: "nas.LOCAL")
    let tRemote = Tunnel(id: "t5", hostId: "H", rp: 9000, lp: 18084, rhost: " 10.9.9.9 ")
    check(IntranetSync.resolveTargetHost(tunnel: tEmpty, host: hostH, matchedIP: "10.0.0.9") == "10.0.0.9", "rhost 为空 -> 发现 IP")
    check(IntranetSync.resolveTargetHost(tunnel: tLoop, host: hostH, matchedIP: "10.0.0.9") == "10.0.0.9", "rhost 127.0.0.1 -> 发现 IP")
    check(IntranetSync.resolveTargetHost(tunnel: tLocal, host: hostH, matchedIP: "10.0.0.9") == "10.0.0.9", "rhost localhost（不区分大小写）-> 发现 IP")
    check(IntranetSync.resolveTargetHost(tunnel: tAddr, host: hostH, matchedIP: "10.0.0.9") == "10.0.0.9", "rhost 等于 H.addr（不区分大小写）-> 发现 IP")
    check(IntranetSync.resolveTargetHost(tunnel: tRemote, host: hostH, matchedIP: "10.0.0.9") == "10.9.9.9", "其他 rhost 保留 trim 后的值")
    let matchH = [IntranetMatch(hostId: "H", hostName: "NAS", ip: "10.0.0.9")]
    let reqs = IntranetSync.planRequests(hosts: [hostH], tunnels: [tEmpty, tLoop, tLocal, tAddr, tRemote], matches: matchH)
    check(reqs.count == 3, "本轮按 targetHost.lower:port 去重 (got=\(reqs.count))")
    check(reqs.map { $0.targetHost + ":" + String($0.targetPort) } == ["10.0.0.9:8080", "10.0.0.9:8081", "10.9.9.9:9000"], "去重后目标顺序")
    check(reqs[0].tunnelId == "t1" && reqs[0].hostId == "H", "去重保留先出现的隧道")

    section("intranet sync upsert")
    var idSeq = 0
    let nextId = { () -> String in idSeq += 1; return "i_new_" + String(idSeq) }
    let reqNew = IntranetSyncRequest(hostId: "H", hostName: "NAS", tunnelId: "t1", fallbackTitle: "隧道网页", targetHost: "10.0.0.9", targetPort: 8080)
    let rNew = IntranetSync.upsert(existing: [], request: reqNew, probe: IntranetSyncProbe(scheme: "http", title: "NAS 首页"), newId: nextId)
    check(rNew.added == 1 && rNew.updated == 0 && rNew.services.count == 1, "upsert 新增计数")
    let created = rNew.services[0]
    check(created.id == "i_new_1" && created.host == "10.0.0.9" && created.port == 8080 && created.scheme == "http" && created.title == "NAS 首页" && created.name == "" && created.sourceHostId == "H" && created.sourceTunnelId == "t1",
          "upsert 新增字段（name 为空，title 为探测标题）")
    let reqFallback = IntranetSyncRequest(hostId: "H", hostName: "NAS", tunnelId: "t2", fallbackTitle: "后台", targetHost: "10.0.0.10", targetPort: 8081)
    let rFb = IntranetSync.upsert(existing: [], request: reqFallback, probe: IntranetSyncProbe(scheme: "https", title: ""), newId: nextId)
    check(rFb.services.first?.title == "后台" && rFb.services.first?.scheme == "https", "探测标题为空时回退 T.web.title")
    let existingTunnel = IntranetService(id: "i_old", host: "10.0.0.5", port: 8080, scheme: "http", title: "旧标题", name: "我的服务", sourceHostId: "H", sourceTunnelId: "t1")
    let rUpd = IntranetSync.upsert(existing: [existingTunnel], request: reqNew, probe: IntranetSyncProbe(scheme: "https", title: "新标题"), newId: nextId)
    check(rUpd.added == 0 && rUpd.updated == 1 && rUpd.services.count == 1, "sourceTunnelId 命中原地更新计数")
    let upd = rUpd.services[0]
    check(upd.id == "i_old" && upd.host == "10.0.0.9" && upd.port == 8080 && upd.scheme == "https" && upd.title == "新标题" && upd.sourceHostId == "H" && upd.name == "我的服务",
          "原地更新 IP/协议/标题，保留 id 与 name")
    let rSame = IntranetSync.upsert(existing: rUpd.services, request: reqNew, probe: IntranetSyncProbe(scheme: "https", title: "新标题"), newId: nextId)
    check(rSame.added == 0 && rSame.updated == 0 && rSame.services == rUpd.services, "相同结果再次 upsert 不计 added/updated")
    let manual = IntranetService(id: "i_manual", host: "10.0.0.9", port: 8080, scheme: "http", title: "手工标题", name: "手工命名")
    let reqAdopt = IntranetSyncRequest(hostId: "H", hostName: "NAS", tunnelId: "t9", fallbackTitle: "", targetHost: "10.0.0.9", targetPort: 8080)
    let rAdopt = IntranetSync.upsert(existing: [manual], request: reqAdopt, probe: IntranetSyncProbe(scheme: "https", title: "探测标题"), newId: nextId)
    check(rAdopt.added == 0 && rAdopt.updated == 1 && rAdopt.services.count == 1, "同地址手工条目被采纳而非新增")
    let adopted = rAdopt.services[0]
    check(adopted.id == "i_manual" && adopted.sourceHostId == "H" && adopted.sourceTunnelId == "t9" && adopted.scheme == "https" && adopted.title == "探测标题" && adopted.name == "手工命名",
          "采纳写入 sourceHostId/sourceTunnelId 并更新 scheme/title，name 不动")
    let manualUpper = IntranetService(id: "i_manual2", host: "NAS.LOCAL", port: 8080, scheme: "http", title: "旧", name: "保留名")
    let reqAdoptCase = IntranetSyncRequest(hostId: "H", hostName: "NAS", tunnelId: "t10", fallbackTitle: "", targetHost: "nas.local", targetPort: 8080)
    let rAdoptCase = IntranetSync.upsert(existing: [manualUpper], request: reqAdoptCase, probe: IntranetSyncProbe(scheme: "http", title: "新"), newId: nextId)
    check(rAdoptCase.added == 0 && rAdoptCase.updated == 1 && rAdoptCase.services[0].id == "i_manual2" && rAdoptCase.services[0].name == "保留名", "同地址采纳不区分大小写且不改 name")

    section("intranet sync apply / skip / preserve")
    let manualOther = IntranetService(id: "i_keep", host: "192.168.50.10", port: 9090, scheme: "http", title: "未扫到保留", name: "老服务")
    let manualSame = IntranetService(id: "i_adopt", host: "10.0.0.12", port: 8082, scheme: "http", title: "", name: "手工")
    let reqsApply = [
        IntranetSyncRequest(hostId: "H", hostName: "NAS", tunnelId: "t1", fallbackTitle: "", targetHost: "10.0.0.9", targetPort: 8080),
        IntranetSyncRequest(hostId: "H", hostName: "NAS", tunnelId: "t2", fallbackTitle: "", targetHost: "10.0.0.11", targetPort: 8081),
        IntranetSyncRequest(hostId: "H", hostName: "NAS", tunnelId: "t3", fallbackTitle: "网页", targetHost: "10.0.0.12", targetPort: 8082)
    ]
    var seq2 = 0
    let applied = IntranetSync.apply(existing: [manualOther, manualSame], requests: reqsApply,
                                     probes: [IntranetSyncProbe(scheme: "http", title: "服务A"), nil, IntranetSyncProbe(scheme: "http", title: "")],
                                     idGenerator: { seq2 += 1; return "i_apply_" + String(seq2) })
    check(applied.services.count == 3, "探测失败跳过不创建、未扫到保留 (got=\(applied.services.count))")
    check(applied.added == 1 && applied.updated == 1, "apply 统计 added=1 updated=1 (got a=\(applied.added) u=\(applied.updated))")
    check(applied.services.first(where: { $0.id == "i_keep" }) == manualOther, "未扫到条目原样保留")
    let appliedAdopt = applied.services.first(where: { $0.id == "i_adopt" })
    check(appliedAdopt?.sourceHostId == "H" && appliedAdopt?.sourceTunnelId == "t3" && appliedAdopt?.name == "手工" && appliedAdopt?.title == "网页",
          "采纳同地址条目且 name 不变、探测空标题回退 T.web.title")
    check(applied.services.contains(where: { $0.id == "i_apply_1" && $0.title == "服务A" && $0.name == "" && $0.sourceHostId == "H" && $0.sourceTunnelId == "t1" }),
          "新增条目 title=探测标题 name 为空")
    check(!applied.services.contains(where: { $0.sourceTunnelId == "t2" }), "探测失败的隧道不创建、不更新")

    section("intranet sync display names")
    var tunnelNamed = Tunnel(id: "tn", hostId: "H", rp: 8080, lp: 18080, name: "  隧道服务  ")
    tunnelNamed.web = WebInfo(title: "网页标题", scheme: "http", status: 200)
    var tunnelUnnamed = Tunnel(id: "tu", hostId: "H", rp: 8080, lp: 18080, name: "   ")
    tunnelUnnamed.web = WebInfo(title: "  Web 标题 ", scheme: "http", status: 200)
    let tunnelPlain = Tunnel(id: "tp", hostId: "H", rp: 8080, lp: 18080, name: "")
    check(IntranetSync.tunnelDisplayName(tunnelNamed) == "隧道服务", "隧道展示名优先 tunnel.name")
    check(IntranetSync.tunnelDisplayName(tunnelUnnamed) == "Web 标题", "隧道名为空回退 web.title")
    check(IntranetSync.tunnelDisplayName(tunnelPlain) == "", "无 name 与 web.title 返回空（沿用现有默认显示）")
    let svcName = IntranetService(id: "i1", host: "10.0.0.9", port: 8080, title: "网页标题", name: "  我的 NAS  ", sourceTunnelId: "tn")
    check(IntranetSync.intranetDisplayName(svcName, tunnels: [tunnelNamed]) == "我的 NAS", "内网展示名优先 name")
    let svcTunnel = IntranetService(id: "i2", host: "10.0.0.9", port: 8081, title: "网页标题", name: "  ", sourceTunnelId: "tn")
    check(IntranetSync.intranetDisplayName(svcTunnel, tunnels: [tunnelNamed]) == "隧道服务", "name 为空回退来源隧道名")
    var tunnelNoName = Tunnel(id: "tempty", hostId: "H", rp: 8080, lp: 18080, name: " ")
    tunnelNoName.web = WebInfo(title: "网页标题", scheme: "http", status: 200)
    let svcTitle = IntranetService(id: "i3", host: "10.0.0.9", port: 8082, title: " 网页标题 ", name: "", sourceTunnelId: "tempty")
    check(IntranetSync.intranetDisplayName(svcTitle, tunnels: [tunnelNoName]) == "网页标题", "来源隧道名为空回退 title（不取 web.title）")
    let svcMissingTunnel = IntranetService(id: "i4", host: "10.0.0.9", port: 8083, title: "标题", name: "", sourceTunnelId: "missing")
    check(IntranetSync.intranetDisplayName(svcMissingTunnel, tunnels: []) == "标题", "来源隧道不存在回退 title")
    let svcFallback = IntranetService(id: "i5", host: "10.0.0.9", port: 8084, title: "   ", name: "", sourceTunnelId: "")
    check(IntranetSync.intranetDisplayName(svcFallback, tunnels: []) == "10.0.0.9:8084", "name/title 均为空回退 host:port")
    let svcWhitespaceName = IntranetService(id: "i6", host: "10.0.0.9", port: 8085, title: "T", name: "   ", sourceTunnelId: "")
    check(IntranetSync.intranetDisplayName(svcWhitespaceName, tunnels: []) == "T", "纯空白 name 回退 title")

    section("intranet sync legacy state decode")
    let oldSvc = #"{"id":"i_old","host":"192.168.1.10","port":8080,"scheme":"http","title":"旧标题"}"#.data(using: .utf8)!
    let oldSvcDec = try? JSONDecoder().decode(IntranetService.self, from: oldSvc)
    check(oldSvcDec?.name == "" && oldSvcDec?.sourceHostId == "" && oldSvcDec?.sourceTunnelId == "" && oldSvcDec?.title == "旧标题",
          "旧 IntranetService JSON 缺新字段默认空串")
    let newSvc = IntranetService(id: "i_new", host: "10.0.0.9", port: 8080, scheme: "https", title: "标题", name: "服务名", sourceHostId: "h1", sourceTunnelId: "t1")
    let newData = try? JSONEncoder().encode(newSvc)
    let newObj = newData.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    check(newObj?["name"] as? String == "服务名" && newObj?["sourceHostId"] as? String == "h1" && newObj?["sourceTunnelId"] as? String == "t1",
          "IntranetService 新字段 JSON 键为 camelCase")
    check(newData.flatMap { try? JSONDecoder().decode(IntranetService.self, from: $0) } == newSvc, "IntranetService 新字段编码解码往返")
    let oldState = #"{"hosts":[],"tunnels":[],"keys":[],"settings":{},"intranet":[{"id":"i_old","host":"192.168.1.10","port":8080,"scheme":"http","title":"旧标题"}]}"#.data(using: .utf8)!
    let oldStateDec = try? JSONDecoder().decode(PersistedState.self, from: oldState)
    check(oldStateDec?.intranet.first?.name == "" && oldStateDec?.intranet.first?.sourceHostId == "" && oldStateDec?.intranet.first?.sourceTunnelId == "" && oldStateDec?.intranet.first?.title == "旧标题",
          "旧 state.json 内网条目兼容解码")

    section("intranet sync messages & core name")
    check(IntranetSync.noTrustedMessage == "没有已信任指纹的主机，请先连接一次主机确认指纹" &&
          IntranetSync.noSubnetMessage == "未找到可扫描的内网网段" &&
          IntranetSync.noMatchMessage == "未发现与已保存主机指纹一致的内网设备" &&
          IntranetSync.busyMessage == "内网同步正在进行中，请稍候…" &&
          IntranetSync.scanningText == "正在扫描内网网段…", "同步统一文案")
    check(IntranetSync.summary(matched: 2, added: 3, updated: 1) == "发现 2 台匹配主机 · 新增 3 个网页服务 · 更新 1 个网页服务", "同步摘要文案")
    let syncCoreDir = tempDir("intranet-sync-core-state")
    let syncSshDir = tempDir("intranet-sync-core-ssh")
    defer {
        try? FileManager.default.removeItem(at: syncCoreDir)
        try? FileManager.default.removeItem(at: syncSshDir)
    }
    let syncCore = AppCore(directory: syncCoreDir, secrets: MemorySecretStore(), sshDirectory: syncSshDir)
    var syncResult: IntranetSyncResult?
    var syncAddError: String?
    syncCore.onEvent = { ev in
        if case .intranetSync(let r) = ev { syncResult = r }
        if case .intranetAdded(let ok, _, let error) = ev, !ok { syncAddError = error }
    }
    await syncCore.syncIntranet()
    check(syncResult?.ok == false && syncResult?.error == IntranetSync.noTrustedMessage, "无已信任指纹主机 -> 统一错误文案")
    check(syncCore.intranet.isEmpty, "无已信任指纹主机不修改内网条目")
    syncResult = nil
    syncCore.intranetSyncing = true
    await syncCore.syncIntranet()
    check(syncResult?.ok == false && syncResult?.error == IntranetSync.busyMessage,
          "同步进行中再次触发 -> 立即回错误事件（前端不会停在 running 态）")
    check(syncCore.intranetSyncing, "同步进行中再次触发 -> 不复位进行中标记")
    syncCore.intranetSyncing = false
    syncCore.hosts = [Host(id: "h_plain", name: "n", addr: "127.0.0.1", port: 22, user: "u", auth: "password", hostKeyFingerprint: "   ")]
    syncResult = nil
    await syncCore.syncIntranet()
    check(syncResult?.error == IntranetSync.noTrustedMessage, "空白指纹主机不计入已信任")
    if let webPort = startTestHTTPServer(response: "HTTP/1.1 200 OK\r\nContent-Length: 38\r\nConnection: close\r\n\r\n<html><title>FileBrowser</title></html>", stall: 0) {
        await syncCore.addIntranet(host: "127.0.0.1", port: webPort, name: "  NAS 面板  ")
        check(syncCore.intranet.count == 1, "addIntranet 带服务名成功 (err=" + (syncAddError ?? "nil") + ")")
        let saved = syncCore.intranet.first(where: { $0.port == webPort })
        check(saved?.name == "NAS 面板" && saved?.title == "FileBrowser" && saved?.sourceHostId == "" && saved?.sourceTunnelId == "",
              "addIntranet 保存 trim 后的服务名，title 仍为探测到的网页标题")
        let reloadedCore = AppCore(directory: syncCoreDir, secrets: MemorySecretStore(), sshDirectory: syncSshDir)
        check(reloadedCore.intranet.first?.name == "NAS 面板" && reloadedCore.intranet.first?.title == "FileBrowser", "服务名持久化到 state.json")
        syncCore.deleteIntranet(saved?.id ?? "")
        check(syncCore.intranet.isEmpty, "deleteIntranet 后为空")
        if let webPort2 = startTestHTTPServer(response: "HTTP/1.1 200 OK\r\nContent-Length: 38\r\nConnection: close\r\n\r\n<html><title>FileBrowser</title></html>", stall: 0) {
            await syncCore.addIntranet(host: "127.0.0.1", port: webPort2, name: "   ")
            check(syncCore.intranet.count == 1, "二次 addIntranet 空服务名成功 (err=" + (syncAddError ?? "nil") + ")")
            check(syncCore.intranet.first?.name == "" && syncCore.intranet.first?.title == "FileBrowser", "服务名纯空白存为空串")
            let finalSvc = syncCore.intranet.first
            check(finalSvc.map { IntranetSync.intranetDisplayName($0, tunnels: syncCore.tunnels) } == "FileBrowser", "服务名为空展示回退网页标题")
            let svcData = finalSvc.flatMap { try? JSONEncoder().encode($0) }
            let svcObj = svcData.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
            check(svcObj?["name"] as? String == "" && svcObj?["title"] as? String == "FileBrowser", "旧式调用 name 存空串，网页标题不写入 name")
        } else {
            check(false, "启动第二个本地 HTTP 测试服务")
        }
    } else {
        check(false, "启动本地 HTTP 测试服务")
    }
}

@MainActor
func testUpdateManager() async {
    section("update")
    check(UpdateVersion.compare("1.1.10", "1.1.9") == 1, "版本比较 1.1.10 > 1.1.9")
    check(UpdateVersion.compare("1.1.6", "1.1.6") == 0, "版本比较 1.1.6 == 1.1.6")
    check(UpdateVersion.compare("1.1.6", "1.2") == -1, "版本比较 1.1.6 < 1.2")
    check(UpdateVersion.compare("v1.1.6", "1.1.6") == 0, "版本比较忽略前缀 v")

    let hexA = String(repeating: "a", count: 64)
    let hexB = String(repeating: "b", count: 64)
    let manifestText = "{\"version\":\"1.1.6\",\"notes\":\"修复若干问题\",\"releasedAt\":\"2026-12-26T22:00:00Z\",\"platforms\":{\"macos\":{\"version\":\"1.1.6\",\"url\":\"https://example.com/DarkMatter-1.1.6-macos.zip\",\"size\":123,\"sha256\":\"" + hexA + "\"},\"android\":{\"version\":\"1.1.6\",\"versionCode\":6,\"url\":\"https://example.com/a.apk\",\"size\":1,\"sha256\":\"" + hexB + "\"}}}"
    let decoded = try? JSONDecoder().decode(UpdateManifest.self, from: Data(manifestText.utf8))
    check(decoded?.platforms?["macos"]?.version == "1.1.6" && decoded?.platforms?["macos"]?.size == 123 && decoded?.platforms?["macos"]?.sha256 == hexA, "解析 update.json platforms.macos")
    check(decoded?.notes == "修复若干问题" && decoded?.platforms?["android"]?.versionCode == 6, "解析 update.json notes / platform versionCode")

    let legacyText = "{\"lastCheckAt\":1700000000,\"readyVersion\":\"\",\"readyFile\":\"\",\"notes\":\"\"}"
    let legacy = try? JSONDecoder().decode(UpdatePersistedState.self, from: Data(legacyText.utf8))
    check(legacy?.lastCheckAt == 1700000000 && legacy?.readySha256 == "" && legacy?.readySize == 0, "旧版 update-state.json（四字段）兼容解码")

    let updDir = tempDir("upd")
    defer { try? FileManager.default.removeItem(at: updDir) }
    let payload = Data("fake-zip-bytes-for-update-test".utf8)
    let sha = UpdateManager.sha256Hex(payload)
    let pkgURL = updDir.appendingPathComponent("DarkMatter-9.9.9-macos.zip")
    try? payload.write(to: pkgURL)
    let manifestURL = updDir.appendingPathComponent("update.json")
    let platform = UpdatePlatformInfo(version: "9.9.9", url: pkgURL.absoluteString, size: Int64(payload.count), sha256: sha)
    let manifestObj = UpdateManifest(version: "9.9.9", notes: "测试更新", platforms: ["macos": platform])
    if let mdata = try? JSONEncoder().encode(manifestObj) { try? mdata.write(to: manifestURL) }

    let stateDir = updDir.appendingPathComponent("state", isDirectory: true)
    try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
    let mgr = UpdateManager(directory: stateDir, currentVersion: "1.1.6", manifestURL: manifestURL)
    var toasts: [String] = []
    mgr.onToast = { toasts.append($0) }
    mgr.restoreOnStartup()
    check(mgr.state.currentVersion == "1.1.6" && !mgr.state.ready, "启动时无持久化 ready 状态")
    await mgr.performCheck(manual: true)
    check(mgr.state.ready && mgr.state.version == "9.9.9" && mgr.state.notes == "测试更新", "检查更新：下载校验通过后 ready")
    check(!mgr.state.checking && !mgr.state.downloading && mgr.state.error.isEmpty, "检查更新：结束后状态归零无错误")
    let readyURL = mgr.readyFileURL
    let readyData = readyURL.flatMap { try? Data(contentsOf: $0) }
    check(readyURL?.deletingLastPathComponent().lastPathComponent == "updates" && readyData == payload, "更新包写入 updates/ 且内容一致")
    let persisted = (try? Data(contentsOf: mgr.stateFileURL)).flatMap { try? JSONDecoder().decode(UpdatePersistedState.self, from: $0) }
    check(persisted?.readyVersion == "9.9.9" && persisted?.readyFile == readyURL?.path && (persisted?.lastCheckAt ?? 0) > 0, "update-state.json 持久化 readyVersion/readyFile/lastCheckAt")
    check(UpdateManager.isSameLocalDay(persisted?.lastCheckAt ?? 0), "lastCheckAt 为本地今天")
    check(toasts.isEmpty, "有新版本时不弹 toast")

    let mgrRestore = UpdateManager(directory: stateDir, currentVersion: "1.1.6", manifestURL: manifestURL)
    mgrRestore.restoreOnStartup()
    check(mgrRestore.state.ready && mgrRestore.state.version == "9.9.9", "启动恢复已持久化且校验通过的 ready")

    let savedPath = readyURL?.path ?? ""
    let mgrNewer = UpdateManager(directory: stateDir, currentVersion: "9.9.9", manifestURL: manifestURL)
    mgrNewer.restoreOnStartup()
    check(!mgrNewer.state.ready, "当前版本 >= readyVersion 时启动清理 ready")
    check(FileManager.default.fileExists(atPath: savedPath) == false, "清理 ready 时删除已下载更新包")

    // 无更新：手动检查 toast「当前已是最新版本」
    let sameDir = updDir.appendingPathComponent("same", isDirectory: true)
    try? FileManager.default.createDirectory(at: sameDir, withIntermediateDirectories: true)
    let sameManifestURL = updDir.appendingPathComponent("update-same.json")
    let samePlatform = UpdatePlatformInfo(version: "1.1.6", url: "https://example.com/x.zip", size: 1, sha256: hexA)
    if let d = try? JSONEncoder().encode(UpdateManifest(version: "1.1.6", notes: "", platforms: ["macos": samePlatform])) {
        try? d.write(to: sameManifestURL)
    }
    let mgrSame = UpdateManager(directory: sameDir, currentVersion: "1.1.6", manifestURL: sameManifestURL)
    var sameToasts: [String] = []
    mgrSame.onToast = { sameToasts.append($0) }
    await mgrSame.performCheck(manual: true)
    check(!mgrSame.state.ready && mgrSame.state.error.isEmpty, "当前已是最新版本：不置 ready")
    check(sameToasts.contains("当前已是最新版本"), "手动检查无更新 toast「当前已是最新版本」")

    // 校验失败：清空临时文件、不置 ready
    let badDir = updDir.appendingPathComponent("bad", isDirectory: true)
    try? FileManager.default.createDirectory(at: badDir, withIntermediateDirectories: true)
    let badManifestURL = updDir.appendingPathComponent("update-bad.json")
    let badPlatform = UpdatePlatformInfo(version: "9.9.9", url: pkgURL.absoluteString, size: Int64(payload.count), sha256: hexA)
    if let d = try? JSONEncoder().encode(UpdateManifest(version: "9.9.9", notes: "", platforms: ["macos": badPlatform])) {
        try? d.write(to: badManifestURL)
    }
    let mgrBad = UpdateManager(directory: badDir, currentVersion: "1.1.6", manifestURL: badManifestURL)
    await mgrBad.performCheck(manual: true)
    let badFiles = (try? FileManager.default.contentsOfDirectory(atPath: mgrBad.updatesDirectory.path)) ?? []
    check(!mgrBad.state.ready && !mgrBad.state.error.isEmpty, "sha256 不匹配：失败且记录 error")
    check(!badFiles.contains(where: { $0.hasSuffix(".part") }) && !badFiles.contains("DarkMatter-9.9.9-macos.zip"), "校验失败：不保留 .part 与更新包")

    // 清单地址环境变量覆盖与默认值
    let mgrEnv = UpdateManager(directory: stateDir, currentVersion: "1.1.6", environment: ["DM_UPDATE_MANIFEST_URL": "http://127.0.0.1:9999/update.json"])
    check(mgrEnv.manifestURL.absoluteString == "http://127.0.0.1:9999/update.json", "DM_UPDATE_MANIFEST_URL 可覆盖清单地址")
    let mgrDefault = UpdateManager(directory: stateDir, currentVersion: "1.1.6", environment: [:])
    check(mgrDefault.manifestURL.absoluteString == "https://github.com/larryluk/darkmatter/releases/latest/download/update.json", "默认清单地址为契约 GitHub URL")
}

@main
struct TestRunner {
    static func main() async {
        await testUnit()
        await testNewFeatures()
        await testIntranetAndTunnelName()
        await testIntranetSync()
        await testUpdateManager()
        await testWeakNetwork()
        let env = ProcessInfo.processInfo.environment
        if env["DM_SKIP_LIVE"] != "1" {
            await testLiveSSH()
        }
        print("")
        print("RESULT passes=\(passes) failures=\(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}
