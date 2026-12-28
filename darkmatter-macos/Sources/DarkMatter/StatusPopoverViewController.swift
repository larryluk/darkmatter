import AppKit
import DarkMatterKit

enum AppAssets {
    static func appIcon(size: CGFloat) -> NSImage {
        let urls: [URL?] = [
            Bundle.module.url(forResource: "AppIcon", withExtension: "png"),
            Bundle.main.url(forResource: "AppIcon", withExtension: "png")
        ]
        for case let url? in urls {
            if let image = NSImage(contentsOf: url) {
                image.size = NSSize(width: size, height: size)
                image.isTemplate = false
                return image
            }
        }
        let fallback = NSImage(named: NSImage.applicationIconName) ?? NSImage(size: NSSize(width: size, height: size))
        fallback.size = NSSize(width: size, height: size)
        return fallback
    }
}

enum StatusPendingAction: String {
    case start
    case stop
}

@MainActor
final class StatusPopoverViewController: NSViewController {
    var onToggleTunnel: ((String) -> Void)?
    var onStartAll: (() -> Void)?
    var onStopAll: (() -> Void)?
    var onOpenWindow: (() -> Void)?
    var onQuit: (() -> Void)?

    private let contentStack = NSStackView()
    private let popoverWidth: CGFloat = 380
    private let rowHeight: CGFloat = 58
    private let maxVisibleRows = 5

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: popoverWidth, height: 240))
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 10
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            contentStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            contentStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            root.widthAnchor.constraint(equalToConstant: popoverWidth)
        ])
        view = root
    }

    func render(snapshot: Snapshot, busy: Set<String>, pending: [String: StatusPendingAction]) {
        _ = view
        for view in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let running = snapshot.tunnels.filter { $0.status == "up" }.count
        addFullWidth(makeHeader(hostCount: snapshot.hosts.count, tunnelCount: snapshot.tunnels.count, running: running))
        addFullWidth(makeSeparator())
        if snapshot.tunnels.isEmpty {
            addFullWidth(makeEmptyState())
        } else {
            addFullWidth(makeTunnelList(snapshot: snapshot, busy: busy, pending: pending))
            addFullWidth(makeBatchBar(snapshot: snapshot, busy: busy, pending: pending))
        }
        addFullWidth(makeSeparator())
        addFullWidth(makeFooter())
        view.layoutSubtreeIfNeeded()
        let fitted = view.fittingSize.height
        preferredContentSize = NSSize(width: popoverWidth, height: max(140, ceil(fitted)))
    }

    private func addFullWidth(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    private func makeLabel(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private func makeHeader(hostCount: Int, tunnelCount: Int, running: Int) -> NSView {
        let icon = NSImageView()
        icon.image = AppAssets.appIcon(size: 30)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 30),
            icon.heightAnchor.constraint(equalToConstant: 30)
        ])
        let title = makeLabel("暗物质", font: .systemFont(ofSize: 15, weight: .semibold), color: .labelColor)
        var parts = ["\(hostCount) 台主机", "\(tunnelCount) 条隧道"]
        if tunnelCount > 0 { parts.append("\(running) 运行中") }
        let summary = makeLabel(parts.joined(separator: " · "), font: .systemFont(ofSize: 11), color: .secondaryLabelColor)
        let text = NSStackView(views: [title, summary])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [icon, text])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    private func makeSeparator() -> NSView {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private func makeEmptyState() -> NSView {
        let container = NSView()
        let title = makeLabel("还没有隧道", font: .systemFont(ofSize: 13, weight: .medium), color: .labelColor)
        let subtitle = makeLabel("打开主窗口添加主机和映射", font: .systemFont(ofSize: 11), color: .secondaryLabelColor)
        let stack = NSStackView(views: [title, subtitle])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14)
        ])
        return container
    }

    private func makeTunnelList(snapshot: Snapshot, busy: Set<String>, pending: [String: StatusPendingAction]) -> NSView {
        let rows = NSStackView()
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 0
        rows.translatesAutoresizingMaskIntoConstraints = false

        for tunnel in snapshot.tunnels {
            let hostName = snapshot.hosts.first(where: { $0.id == tunnel.hostId })?.name ?? "未知主机"
            let row = makeTunnelRow(tunnel: tunnel, hostName: hostName, busy: busy.contains(tunnel.id), pending: pending[tunnel.id])
            row.translatesAutoresizingMaskIntoConstraints = false
            rows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
            row.heightAnchor.constraint(equalToConstant: rowHeight).isActive = true
        }

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(rows)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.scrollerStyle = .overlay
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = snapshot.tunnels.count > maxVisibleRows
        scroll.autohidesScrollers = true
        scroll.documentView = document

        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            rows.topAnchor.constraint(equalTo: document.topAnchor),
            rows.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])

        let visibleRows = min(snapshot.tunnels.count, maxVisibleRows)
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            container.heightAnchor.constraint(equalToConstant: CGFloat(visibleRows) * rowHeight)
        ])
        return container
    }

    private struct RowAppearance {
        let statusText: String
        let tint: NSColor
        let buttonTitle: String
        let buttonEnabled: Bool
    }

    private func appearance(for tunnel: Tunnel, busy: Bool, pending: StatusPendingAction?) -> RowAppearance {
        if pending == .start || (busy && tunnel.status != "up") {
            return RowAppearance(statusText: "正在启动…", tint: .systemBlue, buttonTitle: "处理中", buttonEnabled: false)
        }
        if pending == .stop || (busy && tunnel.status == "up") {
            return RowAppearance(statusText: "正在停止…", tint: .systemOrange, buttonTitle: "处理中", buttonEnabled: false)
        }
        switch tunnel.status {
        case "up":
            var text = "已连接"
            if tunnel.probe == "pending" {
                text += " · 探测中…"
            } else {
                if tunnel.ms > 0 { text += " · \(tunnel.ms) ms" }
                if let web = tunnel.web { text += " · 网页 · \(web.title)" }
            }
            return RowAppearance(statusText: text, tint: .systemGreen, buttonTitle: "停止", buttonEnabled: true)
        case "down":
            var text = "已断开"
            if let error = tunnel.lastError, !error.isEmpty {
                text += " · \(error)"
            } else if tunnel.retryEnabled {
                text += " · 自动重连中"
            }
            return RowAppearance(statusText: text, tint: .systemOrange, buttonTitle: "启动", buttonEnabled: true)
        default:
            return RowAppearance(statusText: "已停止", tint: .tertiaryLabelColor, buttonTitle: "启动", buttonEnabled: true)
        }
    }

    private func makeTunnelRow(tunnel: Tunnel, hostName: String, busy: Bool, pending: StatusPendingAction?) -> NSView {
        let row = NSView()
        let rowAppearance = appearance(for: tunnel, busy: busy, pending: pending)

        let dot = makeLabel("●", font: .systemFont(ofSize: 9), color: rowAppearance.tint)
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.alignment = .center
        dot.setContentCompressionResistancePriority(.required, for: .horizontal)

        let title = makeLabel(hostName, font: .systemFont(ofSize: 13, weight: .medium), color: .labelColor)
        let remoteHost = tunnel.rhost.isEmpty ? "127.0.0.1" : tunnel.rhost
        var detailText = "\(remoteHost):\(tunnel.rp) → 本地 :\(tunnel.lp)"
        if tunnel.lan { detailText += " · 局域网" }
        let detail = makeLabel(detailText, font: .monospacedDigitSystemFont(ofSize: 11, weight: .regular), color: .secondaryLabelColor)
        let status = makeLabel(rowAppearance.statusText, font: .systemFont(ofSize: 11), color: rowAppearance.tint)
        status.toolTip = tunnel.lastError

        let info = NSStackView(views: [title, detail, status])
        info.orientation = .vertical
        info.alignment = .leading
        info.spacing = 1
        info.translatesAutoresizingMaskIntoConstraints = false
        info.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let button = NSButton(title: rowAppearance.buttonTitle, target: self, action: #selector(tunnelButtonClicked(_:)))
        button.identifier = NSUserInterfaceItemIdentifier(tunnel.id)
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.isEnabled = rowAppearance.buttonEnabled
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.toolTip = rowAppearance.buttonTitle == "停止" ? "停止 \(hostName) 的隧道" : "启动 \(hostName) 的隧道"
        button.setAccessibilityIdentifier("tunnel-toggle-\(tunnel.id)")

        row.addSubview(dot)
        row.addSubview(info)
        row.addSubview(button)
        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 2),
            dot.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 10),
            info.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            info.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            info.trailingAnchor.constraint(lessThanOrEqualTo: button.leadingAnchor, constant: -10),
            button.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -2),
            button.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 52)
        ])
        return row
    }

    private func makeBatchBar(snapshot: Snapshot, busy: Set<String>, pending: [String: StatusPendingAction]) -> NSView {
        let hasStartable = snapshot.tunnels.contains { tunnel in
            tunnel.status != "up" && !busy.contains(tunnel.id) && pending[tunnel.id] == nil
        }
        let hasStoppable = snapshot.tunnels.contains { tunnel in
            tunnel.status != "off" || pending[tunnel.id] == .start
        }
        let start = NSButton(title: "全部启动", target: self, action: #selector(startAllClicked(_:)))
        start.bezelStyle = .rounded
        start.controlSize = .small
        start.isEnabled = hasStartable
        start.toolTip = "启动所有已停止的隧道"
        let stop = NSButton(title: "全部停止", target: self, action: #selector(stopAllClicked(_:)))
        stop.bezelStyle = .rounded
        stop.controlSize = .small
        stop.isEnabled = hasStoppable
        stop.toolTip = "停止所有运行中的隧道"
        let spacer = NSView()
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        let bar = NSStackView(views: [start, stop, spacer])
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.spacing = 8
        return bar
    }

    private func makeFooter() -> NSView {
        let open = NSButton(title: "打开主窗口", target: self, action: #selector(openWindowClicked(_:)))
        open.bezelStyle = .rounded
        open.controlSize = .regular
        open.setContentHuggingPriority(.required, for: .horizontal)
        let quit = NSButton(title: "退出暗物质", target: self, action: #selector(quitClicked(_:)))
        quit.bezelStyle = .rounded
        quit.controlSize = .small
        quit.setContentHuggingPriority(.required, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        let footer = NSStackView(views: [open, spacer, quit])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        return footer
    }

    @objc private func tunnelButtonClicked(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        onToggleTunnel?(id)
    }

    @objc private func startAllClicked(_ sender: NSButton) {
        onStartAll?()
    }

    @objc private func stopAllClicked(_ sender: NSButton) {
        onStopAll?()
    }

    @objc private func openWindowClicked(_ sender: NSButton) {
        onOpenWindow?()
    }

    @objc private func quitClicked(_ sender: NSButton) {
        onQuit?()
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
