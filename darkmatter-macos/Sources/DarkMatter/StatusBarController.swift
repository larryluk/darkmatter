import AppKit
import DarkMatterKit

@MainActor
final class StatusBarController: NSObject {
    private let core: AppCore
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let contentController = StatusPopoverViewController()
    private var pending: [String: StatusPendingAction] = [:]
    private var lastSignature = ""
    private var batchStartGeneration = 0
    private let onOpenMainWindow: () -> Void

    init(core: AppCore, onOpenMainWindow: @escaping () -> Void) {
        self.core = core
        self.onOpenMainWindow = onOpenMainWindow
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        configureStatusItem()
        configurePopover()
        refresh(force: true)
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = AppAssets.appIcon(size: 18)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        updateTooltip(snapshot: core.snapshot())
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = contentController
        contentController.onToggleTunnel = { [weak self] id in
            self?.toggleTunnel(id)
        }
        contentController.onStartAll = { [weak self] in
            self?.startAll()
        }
        contentController.onStopAll = { [weak self] in
            self?.stopAll()
        }
        contentController.onOpenWindow = { [weak self] in
            guard let self else { return }
            self.popover.performClose(nil)
            self.onOpenMainWindow()
        }
        contentController.onQuit = {
            NSApp.terminate(nil)
        }
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem.button else { return }
        refresh(force: true)
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func refresh(force: Bool = false) {
        let snapshot = core.snapshot()
        let appearanceName = NSApp.appearance?.name.rawValue ?? "system"
        popover.appearance = NSApp.appearance
        updateTooltip(snapshot: snapshot)
        let signature = makeSignature(snapshot: snapshot, appearanceName: appearanceName)
        guard force || signature != lastSignature else { return }
        lastSignature = signature
        contentController.render(snapshot: snapshot, busy: core.busy, pending: pending)
        popover.contentSize = contentController.preferredContentSize
    }

    private func updateTooltip(snapshot: Snapshot) {
        guard let button = statusItem.button else { return }
        let total = snapshot.tunnels.count
        let running = snapshot.tunnels.filter { $0.status == "up" }.count
        if total == 0 {
            button.toolTip = "暗物质 · 暂无隧道"
            button.setAccessibilityLabel("暗物质，暂无隧道")
        } else {
            button.toolTip = "暗物质 · \(running)/\(total) 条隧道运行中"
            button.setAccessibilityLabel("暗物质，\(running) 条隧道运行中")
        }
    }

    private func makeSignature(snapshot: Snapshot, appearanceName: String) -> String {
        var parts = ["appearance:\(appearanceName)", "hosts:\(snapshot.hosts.count)", "tunnels:\(snapshot.tunnels.count)"]
        for host in snapshot.hosts {
            parts.append("h:\(host.id):\(host.name)")
        }
        for tunnel in snapshot.tunnels {
            let hostName = snapshot.hosts.first(where: { $0.id == tunnel.hostId })?.name ?? ""
            let fields: [String] = [
                tunnel.id, hostName, String(tunnel.rp), String(tunnel.lp), tunnel.rhost,
                tunnel.lan ? "1" : "0", tunnel.status, tunnel.probe, tunnel.web?.title ?? "",
                String(tunnel.ms), tunnel.retryEnabled ? "1" : "0", tunnel.lastError ?? "",
                core.busy.contains(tunnel.id) ? "1" : "0", pending[tunnel.id]?.rawValue ?? ""
            ]
            parts.append("t:" + fields.joined(separator: "|"))
        }
        return parts.joined(separator: "\n")
    }

    private func toggleTunnel(_ id: String) {
        guard let tunnel = core.tunnel(id), pending[id] == nil, !core.busy.contains(id) else { return }
        if tunnel.status == "up" {
            pending[id] = .stop
            refresh(force: true)
            core.stopTunnel(id, quiet: false)
            pending.removeValue(forKey: id)
            refresh(force: true)
            return
        }
        pending[id] = .start
        refresh(force: true)
        Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await self.core.startTunnel(id, quiet: false)
            self.pending.removeValue(forKey: id)
            self.refresh(force: true)
        }
    }

    private func startAll() {
        let ids = core.tunnels.filter { tunnel in
            tunnel.status != "up" && !core.busy.contains(tunnel.id) && pending[tunnel.id] == nil
        }.map(\.id)
        guard !ids.isEmpty else { return }
        batchStartGeneration += 1
        let generation = batchStartGeneration
        for id in ids { pending[id] = .start }
        refresh(force: true)
        Task { @MainActor [weak self] in
            guard let self else { return }
            for id in ids {
                guard self.batchStartGeneration == generation else { break }
                _ = await self.core.startTunnel(id, quiet: true)
            }
            for id in ids { self.pending.removeValue(forKey: id) }
            self.refresh(force: true)
        }
    }

    private func stopAll() {
        batchStartGeneration += 1
        let running = core.tunnels.filter { $0.status != "off" }.map(\.id)
        let starting = pending.filter { $0.value == .start }.map(\.key)
        let ids = Array(Set(running + starting))
        guard !ids.isEmpty else { return }
        for id in ids { pending[id] = .stop }
        refresh(force: true)
        for id in starting {
            core.stopTunnel(id, quiet: true)
        }
        if !running.isEmpty {
            core.batchStop()
        }
        for id in ids {
            if starting.contains(id) && core.busy.contains(id) {
                pending[id] = .stop
            } else {
                pending.removeValue(forKey: id)
            }
        }
        refresh(force: true)
    }
}
