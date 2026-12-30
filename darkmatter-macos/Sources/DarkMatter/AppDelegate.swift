import AppKit
import WebKit
import Network
import DarkMatterKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    let core: AppCore
    var updateManager: UpdateManager?
    var statusBar: StatusBarController?
    var pathMonitor: NWPathMonitor?
    var lastPathSatisfied: Bool?
    var uiReady = false
    var sigSource: DispatchSourceSignal?

    override init() {
        let env = ProcessInfo.processInfo.environment
        let stateDir = env["DM_STATE_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
        let sshDir = env["DM_SSH_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
        if stateDir != nil || sshDir != nil {
            core = AppCore(directory: stateDir, sshDirectory: sshDir)
        } else {
            core = AppCore()
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMenu()
        let frame = NSRect(x: 0, y: 0, width: 1180, height: 800)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "暗物质"
        window.minSize = NSSize(width: 420, height: 620)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("DarkMatterMainWindow")
        window.center()
        let container = NSView(frame: frame)
        container.autoresizingMask = [.width, .height]
        window.contentView = container
        let config = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        ucc.add(self, name: "dm")
        if let scriptPath = ProcessInfo.processInfo.environment["DM_E2E_SCRIPT"], let src = try? String(contentsOfFile: scriptPath, encoding: .utf8) {
            ucc.addUserScript(WKUserScript(source: src, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        config.userContentController = ucc
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: frame, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        container.addSubview(webView)
        if let url = uiURL() {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.loadHTMLString("<html><body style='font-family:-apple-system;padding:40px'>界面资源缺失，请重新构建应用。</body></html>", baseURL: nil)
        }
        core.onEvent = { [weak self] event in
            DispatchQueue.main.async {
                self?.handleCoreEvent(event)
            }
        }
        statusBar = StatusBarController(core: core) { [weak self] in
            self?.showMainWindow()
        }
        core.startTicker()
        let um = UpdateManager(directory: core.store.directory, currentVersion: core.version)
        um.onStateChange = { [weak self] _ in self?.sendUpdateState() }
        um.onToast = { [weak self] text in self?.sendToast(text) }
        updateManager = um
        um.restoreOnStartup()
        um.autoCheckIfNeeded()
        applyAppearanceForMode(core.settings.themeMode)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(systemAppearanceChanged(_:)), name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive(_:)), name: NSApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appWillTerminate(_:)), name: NSApplication.willTerminateNotification, object: nil)
        startNetworkMonitor()
        signal(SIGTERM, SIG_IGN)
        let sig = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sig.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.core.shutdown()
                self?.pathMonitor?.cancel()
                exit(0)
            }
        }
        sig.resume()
        self.sigSource = sig
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func uiURL() -> URL? {
        if let u = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "ui") { return u }
        if let u = Bundle.module.url(forResource: "index", withExtension: "html", subdirectory: "Resources/ui") { return u }
        if let res = Bundle.main.resourceURL {
            let c1 = res.appendingPathComponent("ui/index.html")
            if FileManager.default.fileExists(atPath: c1.path) { return c1 }
        }
        let exeDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        let c2 = exeDir.appendingPathComponent("Resources/ui/index.html")
        if FileManager.default.fileExists(atPath: c2.path) { return c2 }
        return nil
    }

    func setupMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(NSMenuItem(title: "关于暗物质", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: "隐藏暗物质", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(NSMenuItem(title: "显示全部", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: "退出暗物质", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editItem.submenu = editMenu
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        let winItem = NSMenuItem()
        main.addItem(winItem)
        let winMenu = NSMenu(title: "窗口")
        winItem.submenu = winMenu
        winMenu.addItem(NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        winMenu.addItem(NSMenuItem.separator())
        winMenu.addItem(NSMenuItem(title: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        winMenu.addItem(NSMenuItem(title: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
        NSApp.mainMenu = main
        NSApp.windowsMenu = winMenu
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "dm", let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        handleCommand(cmd, body)
    }

    func parseForm(_ d: [String: Any]) -> HostFormData? {
        guard let name = d["name"] as? String, let addr = d["addr"] as? String, let user = d["user"] as? String, let auth = d["auth"] as? String else { return nil }
        var port = 22
        if let p = d["port"] as? Int { port = p }
        else if let s = d["port"] as? String, let p = Int(s) { port = p }
        let editing = d["editingId"] as? String
        let pw = d["password"] as? String ?? ""
        let keyId = d["keyId"] as? String ?? ""
        return HostFormData(editingId: (editing == nil || editing == "") ? nil : editing, name: name, addr: addr, port: port, user: user, auth: auth, password: pw, keyId: keyId)
    }

    func handleCommand(_ cmd: String, _ body: [String: Any]) {
        switch cmd {
        case "e2eLog":
            if let text = body["text"] as? String { appendE2ELog(text) }
        case "e2eDone":
            let ok = body["ok"] as? Bool ?? false
            let summary = body["summary"] as? String ?? ""
            finishE2E(ok: ok, summary: summary)
        case "ready":
            uiReady = true
            sendState()
            sendSystemTheme()
            sendUpdateState()
        case "checkUpdate":
            updateManager?.checkNow(manual: true)
        case "installUpdate":
            installUpdate()
        case "connectDraft":
            if let f = body["form"] as? [String: Any], let form = parseForm(f) {
                Task { self.core.connectDraft(form) }
            }
        case "connectHost":
            if let id = body["hostId"] as? String {
                Task { self.core.startConnectExisting(id) }
            }
        case "retryConnect":
            if let sid = body["sessionId"] as? String {
                Task { self.core.retryConnect(sid) }
            }
        case "connectToEdit":
            if let sid = body["sessionId"] as? String {
                Task { self.core.connectToEdit(sid) }
            }
        case "answerHostKey":
            if let id = body["id"] as? String, let trust = body["trust"] as? Bool {
                Task { self.core.answerHostKey(id: id, trust: trust) }
            }
        case "editHost":
            if let id = body["hostId"] as? String {
                Task { self.core.editHost(id) }
            }
        case "saveHostEdit":
            if let f = body["form"] as? [String: Any], let form = parseForm(f) {
                Task { await self.core.saveHostEdit(form) }
            }
        case "saveNewHost":
            if let f = body["form"] as? [String: Any], let form = parseForm(f) {
                Task { await self.core.saveNewHost(form) }
            }
        case "deleteHost":
            if let id = body["hostId"] as? String {
                Task { await self.core.deleteHost(id) }
            }
        case "createKey":
            if let name = body["name"] as? String, let bits = body["bits"] as? Int {
                Task { await self.core.createKey(name: name, bits: bits) }
            }
        case "importKey":
            if let name = body["name"] as? String, let pem = body["pem"] as? String {
                Task { await self.core.importKey(name: name, pem: pem) }
            }
        case "deleteKey":
            if let id = body["keyId"] as? String {
                Task { self.core.deleteKey(id) }
            }
        case "exportKey":
            if let id = body["keyId"] as? String {
                exportKey(id)
            }
        case "pickPem":
            pickPem()
        case "copyText":
            if let text = body["text"] as? String {
                copyText(text, toast: body["toast"] as? String ?? "已复制")
            }
        case "openExternal":
            if let s = body["url"] as? String, let url = URL(string: s) {
                if NSWorkspace.shared.open(url) {
                    sendToast("已在系统浏览器中打开")
                } else {
                    sendToast("无法打开系统浏览器")
                }
            }
        case "setThemeMode":
            if let m = body["mode"] as? String { Task { self.core.setThemeMode(m) } }
        case "setHbSeconds":
            if let s = body["seconds"] as? Int { Task { self.core.setHbSeconds(s) } }
        case "setDefaultLan":
            if let on = body["on"] as? Bool { Task { self.core.setDefaultLan(on) } }
        case "setAutoReconnect":
            if let on = body["on"] as? Bool { Task { self.core.setAutoReconnect(on) } }
        case "setIntranetEnabled":
            if let on = body["on"] as? Bool { Task { self.core.setIntranetEnabled(on) } }
        case "setIdleMinutes":
            if let m = body["minutes"] as? Int { Task { self.core.setIdleMinutes(m) } }
        case "disconnectHostSession":
            if let id = body["hostId"] as? String {
                Task { await self.core.disconnectHostSession(id) }
            }
        case "startTunnel":
            if let id = body["id"] as? String {
                Task { _ = await self.core.startTunnel(id, quiet: false) }
            }
        case "stopTunnel":
            if let id = body["id"] as? String {
                Task { self.core.stopTunnel(id, quiet: false) }
            }
        case "reconnectNow":
            if let id = body["id"] as? String {
                Task { await self.core.reconnectNow(id) }
            }
        case "sendHeartbeat":
            if let id = body["id"] as? String {
                Task { self.core.sendHeartbeat(id) }
            }
        case "toggleRetry":
            if let id = body["id"] as? String, let on = body["enabled"] as? Bool {
                Task { self.core.toggleRetry(id, enabled: on) }
            }
        case "batchStart":
            Task { await self.core.batchStart() }
        case "batchStop":
            Task { self.core.batchStop() }
        case "restoreLast":
            Task { await self.core.restoreLast() }
        case "addTunnel":
            if let hostId = body["hostId"] as? String, let rp = body["rp"] as? Int, let lp = body["lp"] as? Int {
                let rhost = body["rhost"] as? String ?? ""
                let lan = body["lan"] as? Bool ?? false
                let name = body["name"] as? String ?? ""
                Task { await self.core.addTunnel(hostId: hostId, rhost: rhost, rp: rp, lp: lp, lan: lan, name: name) }
            }
        case "deleteTunnel":
            if let id = body["id"] as? String {
                Task { self.core.deleteTunnel(id) }
            }
        case "renameTunnel":
            if let id = body["id"] as? String {
                let name = body["name"] as? String ?? ""
                Task { self.core.renameTunnel(id: id, name: name) }
            }
        case "addIntranet":
            if let host = body["host"] as? String {
                var port = 0
                if let p = body["port"] as? Int { port = p }
                else if let s = body["port"] as? String, let p = Int(s) { port = p }
                let name = body["name"] as? String ?? ""
                Task { await self.core.addIntranet(host: host, port: port, name: name) }
            }
        case "deleteIntranet":
            if let id = body["id"] as? String {
                Task { self.core.deleteIntranet(id) }
            }
        case "syncIntranet":
            Task { await self.core.syncIntranet() }
        case "clearCredentials":
            Task { await self.core.clearCredentials() }
        default:
            break
        }
    }

    func appendE2ELog(_ text: String) {
        guard let out = ProcessInfo.processInfo.environment["DM_E2E_OUT"] else { return }
        let line = text + String(UnicodeScalar(10)!)
        if let fh = FileHandle(forWritingAtPath: out + ".log") {
            fh.seekToEndOfFile()
            fh.write(Data(line.utf8))
            fh.closeFile()
        } else {
            FileManager.default.createFile(atPath: out + ".log", contents: Data(line.utf8))
        }
    }

    func finishE2E(ok: Bool, summary: String) {
        if let out = ProcessInfo.processInfo.environment["DM_E2E_OUT"] {
            let dict: [String: Any] = ["ok": ok, "summary": summary]
            if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted]) {
                try? data.write(to: URL(fileURLWithPath: out))
            }
        }
        if ProcessInfo.processInfo.environment["DM_E2E_QUIT"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
        }
    }

    func encodeJSON<T: Encodable>(_ value: T) -> String {
        let enc = JSONEncoder()
        guard let data = try? enc.encode(value), let s = String(data: data, encoding: .utf8) else { return "null" }
        return s
    }

    func jsonObject(_ dict: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    func sendJS(_ js: String) {
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func sendToast(_ text: String) {
        sendJS("window.dmReceive(" + jsonObject(["type": "toast", "text": text]) + ")")
    }

    func sendSystemTheme() {
        sendJS("window.dmReceive(" + jsonObject(["type": "systemTheme", "dark": core.systemDark]) + ")")
    }

    func sendState() {
        guard uiReady else { return }
        sendJS("window.dmReceive(" + jsonObject(["type": "state"]) .replacingOccurrences(of: "}", with: ",\"state\":" + encodeJSON(core.snapshot()) + "}") + ")")
    }

    func sendUpdateState() {
        guard uiReady, let um = updateManager else { return }
        sendCodable(["type": "updateState"], key: "state", value: um.state)
    }

    func sendCodable<T: Encodable>(_ base: [String: Any], key: String, value: T) {
        var s = jsonObject(base)
        if let idx = s.lastIndex(of: "}") {
            s.remove(at: idx)
            s += ",\"" + key + "\":" + encodeJSON(value) + "}"
        }
        sendJS("window.dmReceive(" + s + ")")
    }

    func handleCoreEvent(_ event: CoreEvent) {
        switch event {
        case .state(let snap):
            sendState()
            applyAppearanceForMode(snap.settings.themeMode)
            statusBar?.refresh()
        case .toast(let text):
            sendToast(text)
        case .systemTheme(let dark):
            sendJS("window.dmReceive(" + jsonObject(["type": "systemTheme", "dark": dark]) + ")")
        case .hostKeyPrompt(let prompt):
            showMainWindow()
            sendCodable(["type": "hostKeyPrompt"], key: "prompt", value: prompt)
        case .hostKeyResolved:
            sendJS("window.dmReceive(" + jsonObject(["type": "hostKeyResolved"]) + ")")
        case .connectState(let st):
            sendCodable(["type": "connectState"], key: "state", value: st)
        case .keyResult(let r):
            sendCodable(["type": "keyResult"], key: "result", value: r)
        case .hostEdit(let form):
            sendCodable(["type": "hostEdit"], key: "form", value: form)
        case .tunnelAdded(let ok, let error):
            sendJS("window.dmReceive(" + jsonObject(["type": "tunnelAdded", "ok": ok, "error": error ?? NSNull()]) + ")")
        case .intranetAdded(let ok, let id, let error):
            sendJS("window.dmReceive(" + jsonObject(["type": "intranetAdded", "ok": ok, "id": id ?? NSNull(), "error": error ?? NSNull()]) + ")")
        case .intranetSync(let result):
            sendCodable(["type": "intranetSync"], key: "result", value: result)
        case .hostSaved(let ok, let error, let editing):
            sendJS("window.dmReceive(" + jsonObject(["type": "hostSaved", "ok": ok, "error": error ?? NSNull(), "editing": editing]) + ")")
        }
    }

    func isSystemDark() -> Bool {
        let appearance = NSApp.effectiveAppearance
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    func applyAppearanceForMode(_ mode: String) {
        let appearance: NSAppearance?
        if mode == "dark" { appearance = NSAppearance(named: .darkAqua) }
        else if mode == "light" { appearance = NSAppearance(named: .aqua) }
        else { appearance = nil }
        NSApp.appearance = appearance
        window?.appearance = appearance
        if mode == "system" {
            let dark = isSystemDark()
            if dark != core.systemDark {
                core.systemDark = dark
                sendSystemTheme()
            }
        }
    }

    @objc func systemAppearanceChanged(_ note: Notification) {
        if core.settings.themeMode == "system" {
            let dark = isSystemDark()
            core.systemDark = dark
            sendSystemTheme()
        }
    }

    @objc func appDidBecomeActive(_ note: Notification) {
        core.handleForeground()
    }

    @objc func appWillTerminate(_ note: Notification) {
        core.shutdown()
        pathMonitor?.cancel()
    }

    func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                if let last = self.lastPathSatisfied, last == ok { return }
                let first = self.lastPathSatisfied == nil
                self.lastPathSatisfied = ok
                if first { return }
                self.core.handleNetworkChange(available: ok)
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.darkmatter.network"))
        pathMonitor = monitor
    }

    func pickPem() {
        let panel = NSOpenPanel()
        panel.title = "选择私钥文件"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.beginSheetModal(for: window) { [weak self] resp in
            Task { @MainActor in
                guard let self else { return }
                if resp == .OK, let url = panel.url {
                    let r = PemFileReader.read(url: url)
                    self.sendCodable(["type": "pemPicked"], key: "result", value: r)
                } else {
                    self.sendCodable(["type": "pemPicked"], key: "result", value: PemPickResult(cancelled: true))
                }
            }
        }
    }

    func exportKey(_ keyId: String) {
        if core.isDefaultKey(keyId) {
            sendToast("默认密钥由 ~/.ssh 管理，无法在应用内导出")
            return
        }
        let name = core.key(keyId)?.name ?? "key"
        let panel = NSSavePanel()
        panel.title = "导出私钥"
        panel.nameFieldStringValue = name + ".pem"
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { [weak self] resp in
            Task { @MainActor in
                guard let self else { return }
                if resp == .OK, let url = panel.url {
                    let pem = self.core.keyPrivate(keyId)
                    do {
                        try pem.write(to: url, atomically: true, encoding: .utf8)
                        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                        self.sendToast("私钥已导出")
                    } catch {
                        self.sendToast("导出失败或已取消")
                    }
                } else {
                    self.sendToast("导出失败或已取消")
                }
            }
        }
    }

    func copyText(_ text: String, toast: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        sendToast(toast)
    }

    // MARK: - 安装更新（退出后由独立脚本进程替换 .app 并重启）

    func installUpdate() {
        guard let um = updateManager, um.state.ready, let zipURL = um.readyFileURL else {
            sendToast("更新包不存在，请重新检查更新")
            return
        }
        let appURL = Bundle.main.bundleURL
        let pid = ProcessInfo.processInfo.processIdentifier
        let fm = FileManager.default
        let logDir = zipURL.deletingLastPathComponent()
        try? fm.createDirectory(at: logDir, withIntermediateDirectories: true)
        let logURL = logDir.appendingPathComponent("install.log")
        let scriptURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("dm-update-install-" + String(pid) + ".sh")
        do {
            try AppDelegate.installScript.write(to: scriptURL, atomically: true, encoding: .utf8)
        } catch {
            um.markInstallFailed()
            sendToast("无法启动更新安装")
            return
        }
        um.markInstalling()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = [scriptURL.path, String(pid), zipURL.path, appURL.path, logURL.path]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            um.markInstallFailed()
            sendToast("无法启动更新安装")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            NSApp.terminate(nil)
        }
    }

    static let installScript = """
#!/bin/bash
set -u
PID="$1"
ZIP="$2"
APP="$3"
LOG="$4"
log() { printf '[%s] %s\\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG" 2>/dev/null; }
log "update helper started pid=$PID zip=$ZIP app=$APP"
i=0
while [ "$i" -lt 300 ]; do
  if ! kill -0 "$PID" 2>/dev/null; then break; fi
  sleep 0.1
  i=$((i + 1))
done
if kill -0 "$PID" 2>/dev/null; then
  log "old app still running, abort"
  open -n "$APP" >> "$LOG" 2>&1
  exit 1
fi
WORK="$(mktemp -d /tmp/dm-update.XXXXXX)"
if ! ditto -x -k "$ZIP" "$WORK" >> "$LOG" 2>&1; then
  log "unzip failed"
  rm -rf "$WORK"
  open -n "$APP" >> "$LOG" 2>&1
  exit 1
fi
NEW="$WORK/DarkMatter.app"
if [ ! -d "$NEW" ]; then
  NEW="$(find "$WORK" -maxdepth 3 -type d -name 'DarkMatter.app' 2>/dev/null | head -n 1)"
fi
if [ -z "${NEW:-}" ] || [ ! -d "$NEW" ]; then
  log "DarkMatter.app not found in update zip"
  rm -rf "$WORK"
  open -n "$APP" >> "$LOG" 2>&1
  exit 1
fi
BAK="${APP}.dmbackup.$$"
if ! mv "$APP" "$BAK" >> "$LOG" 2>&1; then
  log "backup old app failed"
  rm -rf "$WORK"
  open -n "$APP" >> "$LOG" 2>&1
  exit 1
fi
if cp -R "$NEW" "$APP" >> "$LOG" 2>&1; then
  xattr -dr com.apple.quarantine "$APP" >> "$LOG" 2>&1 || true
  rm -rf "$BAK" "$WORK"
  log "update installed, relaunching"
  open -n "$APP" >> "$LOG" 2>&1
  rm -f "$0"
  exit 0
else
  log "replace failed, rollback"
  rm -rf "$APP"
  mv "$BAK" "$APP" >> "$LOG" 2>&1
  rm -rf "$WORK"
  open -n "$APP" >> "$LOG" 2>&1
  rm -f "$0"
  exit 1
fi
"""

    func showMainWindow() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        sendState()
        sendSystemTheme()
        sendUpdateState()
    }

    func hideMainWindowToBackground() {
        window.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag || window.isMiniaturized {
            showMainWindow()
            return false
        }
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === window else { return true }
        hideMainWindowToBackground()
        return false
    }
}
