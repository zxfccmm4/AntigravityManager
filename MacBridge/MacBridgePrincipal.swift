import AppKit
import Foundation
import QuartzCore

@objc(AGMacBridgePrincipal)
public final class MacBridgePrincipal: NSObject, MacBridgePlugin {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var popoverController: ControlCenterPopoverViewController?
    private weak var delegate: MacBridgeDelegate?
    private var latestPayload: NSDictionary = [:]
    private var eventMonitor: Any?

    private lazy var bridgeBundle = Bundle(for: MacBridgePrincipal.self)

    public override init() {
        super.init()
    }

    deinit {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    // MARK: - Menu Bar Setup

    public func setupMenuBar(enabled: Bool, delegate: MacBridgeDelegate) {
        self.delegate = delegate
        DispatchQueue.main.async {
            self.setMenuBarEnabled(enabled)
        }
    }

    public func setMenuBarEnabled(_ enabled: Bool) {
        DispatchQueue.main.async {
            if enabled {
                self.installStatusItemIfNeeded()
            } else {
                self.popover?.performClose(nil)
                if let item = self.statusItem {
                    NSStatusBar.system.removeStatusItem(item)
                    self.statusItem = nil
                }
            }
        }
    }

    public func updateMenuBarSnapshot(_ payload: NSDictionary) {
        DispatchQueue.main.async {
            self.latestPayload = payload
            self.popoverController?.apply(payload: payload)
            self.updateStatusBarButton(with: payload)
        }
    }

    private func updateStatusBarButton(with payload: NSDictionary) {
        guard let button = statusItem?.button else { return }
        let hasAccounts = (payload["hasAccounts"] as? Bool) ?? false
        let isRefreshing = (payload["isRefreshing"] as? Bool) ?? false
        let gemini = (payload["activeGeminiPct"] as? Int) ?? 0
        let claude = (payload["activeClaudePct"] as? Int) ?? 0

        if isRefreshing {
            button.title = " ↻"
        } else if hasAccounts {
            let avg = (gemini + claude) / 2
            button.title = " \(avg)%"
        } else {
            button.title = ""
        }

        let email = (payload["activeEmail"] as? String) ?? "尚未绑定账号"
        let g5 = formatOptionalPct(payload["activeG5h"] as? Int)
        let g7 = formatOptionalPct(payload["activeG7d"] as? Int)
        let c5 = formatOptionalPct(payload["activeC5h"] as? Int)
        let c7 = formatOptionalPct(payload["activeC7d"] as? Int)
        button.toolTip = "Antigravity · \(email)\nGemini: 5h \(g5) / 7d \(g7)\nClaude: 5h \(c5) / 7d \(c7)\n左键打开控制中心 · 右键极速切号"
    }

    private func formatOptionalPct(_ val: Int?) -> String {
        guard let val, val >= 0 else { return "—" }
        return "\(val)%"
    }

    private func loadMenuBarTemplateImage() -> NSImage? {
        if let img = bridgeBundle.image(forResource: NSImage.Name("MenuBarIconTemplate")) {
            let copy = (img.copy() as? NSImage) ?? img
            copy.size = NSSize(width: 17, height: 17)
            copy.isTemplate = true
            return copy
        }
        if let url = bridgeBundle.url(forResource: "MenuBarIconTemplate@2x", withExtension: "png")
            ?? bridgeBundle.url(forResource: "MenuBarIconTemplate", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            img.size = NSSize(width: 17, height: 17)
            img.isTemplate = true
            return img
        }
        let fallback = NSImage(systemSymbolName: "a.circle.fill", accessibilityDescription: "Antigravity Manager")
        fallback?.isTemplate = true
        return fallback
    }

    private func loadBrandMarkImage() -> NSImage? {
        if let img = bridgeBundle.image(forResource: NSImage.Name("BrandMark")) {
            let copy = (img.copy() as? NSImage) ?? img
            copy.size = NSSize(width: 26, height: 26)
            return copy
        }
        if let url = bridgeBundle.url(forResource: "BrandMark@2x", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            img.size = NSSize(width: 26, height: 26)
            return img
        }
        return NSImage(systemSymbolName: "bolt.circle.fill", accessibilityDescription: "Antigravity")
    }

    private func installStatusItemIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = loadMenuBarTemplateImage()
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        let vc = ControlCenterPopoverViewController(brandImage: loadBrandMarkImage())
        vc.onOpenMain = { [weak self] in
            self?.popover?.performClose(nil)
            self?.activateMainApp()
            self?.delegate?.macBridgeDidRequestOpenMainWindow()
        }
        vc.onRefresh = { [weak self] in
            self?.delegate?.macBridgeDidRequestRefresh()
        }
        vc.onSmartSwitch = { [weak self] targetHost in
            if targetHost == "all" {
                self?.delegate?.macBridgeDidRequestSmartSwitch()
            } else {
                self?.delegate?.macBridgeDidRequestSwitchAccount("__smart__", targetHost: targetHost)
            }
        }
        vc.onSwitchAccount = { [weak self] accId, host in
            self?.delegate?.macBridgeDidRequestSwitchAccount(accId, targetHost: host)
        }
        vc.onQuit = { [weak self] in
            self?.delegate?.macBridgeDidRequestQuit()
            NSApplication.shared.terminate(nil)
        }
        vc.apply(payload: latestPayload)
        popoverController = vc

        let pop = NSPopover()
        pop.contentSize = NSSize(width: 392, height: 548)
        pop.behavior = .transient
        pop.animates = true
        pop.contentViewController = vc
        popover = pop
    }

    @objc private func handleStatusBarClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            popover?.performClose(nil)
            showQuickContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func showQuickContextMenu() {
        guard let button = statusItem?.button, let item = statusItem else { return }
        let menu = NSMenu()

        let activeEmail = (latestPayload["activeEmail"] as? String) ?? "尚未绑定账号"
        let headerItem = NSMenuItem(title: "当前：\(activeEmail)", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let smartItem = NSMenuItem(title: "⚡ 一键智能热切全部宿主", action: #selector(contextSmartSwitch), keyEquivalent: "")
        smartItem.target = self
        menu.addItem(smartItem)

        menu.addItem(.separator())

        let accounts = (latestPayload["accounts"] as? [[String: Any]]) ?? []
        if accounts.isEmpty {
            let emptyItem = NSMenuItem(title: "暂无可用账号", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for acc in accounts.prefix(12) {
                let id = (acc["id"] as? String) ?? ""
                let email = (acc["email"] as? String) ?? ""
                let tier = (acc["tier"] as? String) ?? "FREE"
                let isActive = (acc["isActive"] as? Bool) ?? false
                let g5 = formatOptionalPct(acc["g5h"] as? Int)
                let g7 = formatOptionalPct(acc["g7d"] as? Int)
                let c5 = formatOptionalPct(acc["c5h"] as? Int)
                let c7 = formatOptionalPct(acc["c7d"] as? Int)
                let title = "\(email)  [\(tier)]  G \(g5)/\(g7) · C \(c5)/\(c7)"
                let accItem = NSMenuItem(title: title, action: #selector(contextSwitchAccount(_:)), keyEquivalent: "")
                accItem.target = self
                accItem.representedObject = id
                accItem.state = isActive ? .on : .off
                menu.addItem(accItem)
            }
        }

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "刷新全部配额", action: #selector(contextRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let openItem = NSMenuItem(title: "打开 Antigravity Manager", action: #selector(contextOpenMain), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出", action: #selector(contextQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        button.performClick(nil)
        item.menu = nil
    }

    @objc private func contextSmartSwitch() {
        delegate?.macBridgeDidRequestSmartSwitch()
    }

    @objc private func contextSwitchAccount(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, !id.isEmpty else { return }
        delegate?.macBridgeDidRequestSwitchAccount(id, targetHost: "all")
    }

    @objc private func contextRefresh() {
        delegate?.macBridgeDidRequestRefresh()
    }

    @objc private func contextOpenMain() {
        activateMainApp()
        delegate?.macBridgeDidRequestOpenMainWindow()
    }

    @objc private func contextQuit() {
        delegate?.macBridgeDidRequestQuit()
        NSApplication.shared.terminate(nil)
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let pop = popover, let button = statusItem?.button else { return }
        if pop.isShown {
            pop.performClose(sender)
        } else {
            popoverController?.apply(payload: latestPayload)
            pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - Process & Workspace Operations

    public func runCommand(_ executable: String, arguments: [String], stdin: String?) -> NSDictionary {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        if let stdin {
            let stdinPipe = Pipe()
            process.standardInput = stdinPipe
            do {
                try process.run()
                if let data = stdin.data(using: .utf8) {
                    stdinPipe.fileHandleForWriting.write(data)
                }
                stdinPipe.fileHandleForWriting.closeFile()
            } catch {
                return ["exitCode": Int32(-1), "stdout": "", "stderr": error.localizedDescription]
            }
        } else {
            do {
                try process.run()
            } catch {
                return ["exitCode": Int32(-1), "stdout": "", "stderr": error.localizedDescription]
            }
        }

        process.waitUntilExit()
        let outStr = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let errStr = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return [
            "exitCode": process.terminationStatus,
            "stdout": outStr,
            "stderr": errStr
        ]
    }

    public func findProcessPIDs(matchingPattern pattern: String) -> [NSNumber] {
        let res = runCommand("/usr/bin/pgrep", arguments: ["-f", pattern], stdin: nil)
        guard let exit = res["exitCode"] as? Int32, exit == 0,
              let stdout = res["stdout"] as? String else {
            return []
        }
        let selfPid = ProcessInfo.processInfo.processIdentifier
        return stdout
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
            .filter { $0 > 0 && $0 != selfPid }
            .map { NSNumber(value: $0) }
    }

    public func terminateProcesses(_ pids: [NSNumber], force: Bool) {
        let sig: Int32 = force ? SIGKILL : SIGTERM
        for num in pids {
            let pid = num.int32Value
            if pid > 0 && pid != ProcessInfo.processInfo.processIdentifier {
                _ = kill(pid, sig)
            }
        }
    }

    public func launchApplication(named appName: String) -> Bool {
        let res = runCommand("/usr/bin/open", arguments: ["-a", appName], stdin: nil)
        return (res["exitCode"] as? Int32) == 0
    }

    public func openFolderInFinder(_ path: String) {
        DispatchQueue.main.async {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
        }
    }

    public func openURLInBrowser(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        DispatchQueue.main.async {
            NSWorkspace.shared.open(url)
        }
    }

    public func activateMainApp() {
        DispatchQueue.main.async {
            NSApplication.shared.unhide(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            for window in NSApplication.shared.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }
}

// MARK: - macOS 26 Control Center Liquid Glass Popover

private final class ControlCenterPopoverViewController: NSViewController {
    var onOpenMain: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onSmartSwitch: ((String) -> Void)?
    var onSwitchAccount: ((String, String) -> Void)?
    var onQuit: (() -> Void)?

    private let contentWidth: CGFloat = 360
    private let brandImage: NSImage?
    private let modeSegment = NSSegmentedControl(labels: ["一键切号", "今日遥测"], trackingMode: .selectOne, target: nil, action: nil)
    private let refreshBtn = NSButton()
    private let headerSubLabel = NSTextField(labelWithString: "4 宿主实时监控")

    private let quickSwitchView = NSStackView()
    private let telemetryView = NSStackView()

    // Active Hero Card with 5h/7d dual-window meters
    private let activeEmailLabel = NSTextField(labelWithString: "尚未绑定账号")
    private let activeTierPill = PillBadgeNSView()
    private let geminiDualMeter = DualWindowMeterNSView(poolName: "Gemini", symbol: "sparkles", tint: .systemBlue)
    private let claudeDualMeter = DualWindowMeterNSView(poolName: "Claude", symbol: "brain.head.profile", tint: .systemOrange)

    // Interactive Target Host Selector (All / App / IDE / ACP / CLI)
    private var selectedTargetHost: String = "all"
    private let hostChipStack = NSStackView()
    private var hostChips: [String: HostChipButton] = [:]
    private let smartSwitchBtn = NSButton()

    // Scrollable 1-Click Account Switch List
    private let accountsScrollView = NSScrollView()
    private let accountsListStack = NSStackView()
    private var lastAccountsSignature: String = ""

    // Telemetry Controls
    private let kpiTokens = MiniKPITile(title: "今日总 Token", symbol: "sum", tint: .systemBlue)
    private let kpiCache = MiniKPITile(title: "缓存命中率", symbol: "bolt.shield.fill", tint: .systemGreen)
    private let kpiSpeed = MiniKPITile(title: "平均速率", symbol: "speedometer", tint: .systemOrange)
    private let kpiTurns = MiniKPITile(title: "会话轮次", symbol: "bubble.left.fill", tint: .systemPurple)
    private let sparkbarView = Mini24hSparkbarView()
    private let topModelsStack = NSStackView()
    private var lastModelsSignature: String = ""

    init(brandImage: NSImage?) {
        self.brandImage = brandImage
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 392, height: 548))
        self.view = root
        buildUI(in: root)
    }

    private func buildUI(in root: NSView) {
        let glassContainer = NSGlassEffectContainerView()
        glassContainer.spacing = 10
        glassContainer.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(glassContainer)
        NSLayoutConstraint.activate([
            glassContainer.topAnchor.constraint(equalTo: root.topAnchor),
            glassContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            glassContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            glassContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 10
        mainStack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 12, right: 16)
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        glassContainer.contentView = mainStack

        // 1. Brand Header
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 10

        let logoView = NSImageView(image: brandImage ?? NSImage())
        logoView.imageScaling = .scaleProportionallyUpOrDown
        logoView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            logoView.widthAnchor.constraint(equalToConstant: 26),
            logoView.heightAnchor.constraint(equalToConstant: 26)
        ])

        let titleLabel = NSTextField(labelWithString: "Antigravity")
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        headerSubLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        headerSubLabel.textColor = .secondaryLabelColor
        let titleCol = NSStackView(views: [titleLabel, headerSubLabel])
        titleCol.orientation = .vertical
        titleCol.alignment = .leading
        titleCol.spacing = 1

        refreshBtn.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "刷新")
        refreshBtn.bezelStyle = .circular
        refreshBtn.controlSize = .regular
        refreshBtn.toolTip = "刷新配额与今日遥测"
        refreshBtn.target = self
        refreshBtn.action = #selector(handleRefresh)

        let openIconBtn = NSButton(image: NSImage(systemSymbolName: "macwindow", accessibilityDescription: "主窗口")!, target: self, action: #selector(handleOpenMain))
        openIconBtn.bezelStyle = .circular
        openIconBtn.controlSize = .regular
        openIconBtn.toolTip = "打开 Antigravity Manager 主窗口"

        headerRow.addArrangedSubview(logoView)
        headerRow.addArrangedSubview(titleCol)
        headerRow.addArrangedSubview(NSView())
        headerRow.addArrangedSubview(refreshBtn)
        headerRow.addArrangedSubview(openIconBtn)
        mainStack.addArrangedSubview(headerRow)
        headerRow.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        // 2. Mode Segmented Pill
        modeSegment.selectedSegment = 0
        modeSegment.segmentStyle = .capsule
        modeSegment.target = self
        modeSegment.action = #selector(modeChanged)
        mainStack.addArrangedSubview(modeSegment)
        modeSegment.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        // 3. Quick Switch Page
        buildQuickSwitchPage()
        mainStack.addArrangedSubview(quickSwitchView)

        // 4. Telemetry Page
        buildTelemetryPage()
        telemetryView.isHidden = true
        mainStack.addArrangedSubview(telemetryView)

        // 5. Footer
        let divider = NSBox()
        divider.boxType = .separator
        mainStack.addArrangedSubview(divider)
        divider.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.alignment = .centerY
        let openMainBtn = NSButton(title: "打开主窗口", target: self, action: #selector(handleOpenMain))
        openMainBtn.bezelStyle = .accessoryBarAction
        openMainBtn.font = .systemFont(ofSize: 12, weight: .medium)

        let hintLbl = NSTextField(labelWithString: "右键图标极速切号")
        hintLbl.font = .systemFont(ofSize: 10.5, weight: .regular)
        hintLbl.textColor = .tertiaryLabelColor

        let quitBtn = NSButton(title: "退出", target: self, action: #selector(handleQuit))
        quitBtn.bezelStyle = .accessoryBarAction
        quitBtn.font = .systemFont(ofSize: 12, weight: .medium)
        quitBtn.contentTintColor = .secondaryLabelColor

        footer.addArrangedSubview(openMainBtn)
        footer.addArrangedSubview(NSView())
        footer.addArrangedSubview(hintLbl)
        footer.addArrangedSubview(NSView())
        footer.addArrangedSubview(quitBtn)
        mainStack.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
    }

    private func buildQuickSwitchPage() {
        quickSwitchView.orientation = .vertical
        quickSwitchView.alignment = .leading
        quickSwitchView.spacing = 10

        // Hero Liquid Glass Card with 5h / 7d Dual Windows
        let heroGlass = makeGlassCard(cornerRadius: 14, interactive: true)
        let heroInner = NSStackView()
        heroInner.orientation = .vertical
        heroInner.alignment = .leading
        heroInner.spacing = 8
        heroInner.edgeInsets = NSEdgeInsets(top: 11, left: 12, bottom: 11, right: 12)

        let topRow = NSStackView()
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        activeEmailLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        activeEmailLabel.lineBreakMode = .byTruncatingMiddle
        topRow.addArrangedSubview(activeEmailLabel)
        topRow.addArrangedSubview(NSView())
        topRow.addArrangedSubview(activeTierPill)

        heroInner.addArrangedSubview(topRow)
        heroInner.addArrangedSubview(geminiDualMeter)
        heroInner.addArrangedSubview(claudeDualMeter)
        topRow.widthAnchor.constraint(equalToConstant: contentWidth - 24).isActive = true
        geminiDualMeter.widthAnchor.constraint(equalToConstant: contentWidth - 24).isActive = true
        claudeDualMeter.widthAnchor.constraint(equalToConstant: contentWidth - 24).isActive = true

        heroGlass.contentView = heroInner
        quickSwitchView.addArrangedSubview(heroGlass)
        heroGlass.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        // Target Host Selector Chips
        hostChipStack.orientation = .horizontal
        hostChipStack.distribution = .fillEqually
        hostChipStack.spacing = 6
        hostChipStack.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let hostDefs: [(String, String)] = [
            ("all", "全部"),
            ("app", "App"),
            ("ide", "IDE"),
            ("plugin", "ACP"),
            ("agy", "CLI")
        ]
        for (raw, label) in hostDefs {
            let chip = HostChipButton(rawValue: raw, title: label) { [weak self] selected in
                self?.selectTargetHost(selected)
            }
            hostChips[raw] = chip
            hostChipStack.addArrangedSubview(chip)
        }
        updateHostChipSelection()
        quickSwitchView.addArrangedSubview(hostChipStack)

        // Prominent Smart Switch Pill
        smartSwitchBtn.image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)
        smartSwitchBtn.imagePosition = .imageLeading
        smartSwitchBtn.bezelStyle = .rounded
        smartSwitchBtn.controlSize = .large
        smartSwitchBtn.bezelColor = .controlAccentColor
        smartSwitchBtn.contentTintColor = .white
        smartSwitchBtn.font = .systemFont(ofSize: 12.5, weight: .semibold)
        smartSwitchBtn.target = self
        smartSwitchBtn.action = #selector(handleSmartSwitch)
        updateSmartSwitchTitle()
        quickSwitchView.addArrangedSubview(smartSwitchBtn)
        smartSwitchBtn.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        // 1-Click Account Switch List Header
        let listHeader = NSTextField(labelWithString: "点击任意账号一键热切（含 5h / 7d 余量）")
        listHeader.font = .systemFont(ofSize: 11, weight: .semibold)
        listHeader.textColor = .secondaryLabelColor
        quickSwitchView.addArrangedSubview(listHeader)

        // Scrollable Accounts Container
        accountsListStack.orientation = .vertical
        accountsListStack.alignment = .leading
        accountsListStack.spacing = 5
        accountsListStack.translatesAutoresizingMaskIntoConstraints = false

        let clipDoc = FlippedView()
        clipDoc.translatesAutoresizingMaskIntoConstraints = false
        clipDoc.addSubview(accountsListStack)
        NSLayoutConstraint.activate([
            accountsListStack.topAnchor.constraint(equalTo: clipDoc.topAnchor),
            accountsListStack.leadingAnchor.constraint(equalTo: clipDoc.leadingAnchor),
            accountsListStack.trailingAnchor.constraint(equalTo: clipDoc.trailingAnchor),
            accountsListStack.bottomAnchor.constraint(equalTo: clipDoc.bottomAnchor),
            clipDoc.widthAnchor.constraint(equalToConstant: contentWidth)
        ])

        accountsScrollView.drawsBackground = false
        accountsScrollView.hasVerticalScroller = true
        accountsScrollView.autohidesScrollers = true
        accountsScrollView.borderType = .noBorder
        accountsScrollView.documentView = clipDoc
        accountsScrollView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            accountsScrollView.widthAnchor.constraint(equalToConstant: contentWidth),
            accountsScrollView.heightAnchor.constraint(equalToConstant: 162)
        ])
        quickSwitchView.addArrangedSubview(accountsScrollView)
    }

    private func buildTelemetryPage() {
        telemetryView.orientation = .vertical
        telemetryView.alignment = .leading
        telemetryView.spacing = 10

        let row1 = NSStackView(views: [kpiTokens, kpiCache])
        row1.orientation = .horizontal
        row1.distribution = .fillEqually
        row1.spacing = 8
        row1.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let row2 = NSStackView(views: [kpiSpeed, kpiTurns])
        row2.orientation = .horizontal
        row2.distribution = .fillEqually
        row2.spacing = 8
        row2.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        telemetryView.addArrangedSubview(row1)
        telemetryView.addArrangedSubview(row2)

        let sparkGlass = makeGlassCard(cornerRadius: 14, interactive: false)
        let sparkInner = NSStackView()
        sparkInner.orientation = .vertical
        sparkInner.alignment = .leading
        sparkInner.spacing = 8
        sparkInner.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        let sparkTitle = NSTextField(labelWithString: "今日 24 小时 Token 节奏")
        sparkTitle.font = .systemFont(ofSize: 11, weight: .semibold)
        sparkTitle.textColor = .secondaryLabelColor
        sparkbarView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            sparkbarView.widthAnchor.constraint(equalToConstant: contentWidth - 24),
            sparkbarView.heightAnchor.constraint(equalToConstant: 72)
        ])
        sparkInner.addArrangedSubview(sparkTitle)
        sparkInner.addArrangedSubview(sparkbarView)
        sparkGlass.contentView = sparkInner
        telemetryView.addArrangedSubview(sparkGlass)
        sparkGlass.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

        let modelsGlass = makeGlassCard(cornerRadius: 14, interactive: false)
        topModelsStack.orientation = .vertical
        topModelsStack.alignment = .leading
        topModelsStack.spacing = 7
        topModelsStack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        modelsGlass.contentView = topModelsStack
        telemetryView.addArrangedSubview(modelsGlass)
        modelsGlass.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
    }

    private func makeGlassCard(cornerRadius: CGFloat, interactive: Bool) -> NSGlassEffectView {
        let g = NSGlassEffectView()
        g.style = .regular
        g.cornerRadius = cornerRadius
        if #available(macOS 27.0, *) {
            g.effectIsInteractive = interactive
        }
        return g
    }

    private func selectTargetHost(_ raw: String) {
        selectedTargetHost = raw
        updateHostChipSelection()
        updateSmartSwitchTitle()
    }

    private func updateHostChipSelection() {
        for (key, chip) in hostChips {
            chip.setSelected(key == selectedTargetHost)
        }
    }

    private func updateSmartSwitchTitle() {
        let label: String
        switch selectedTargetHost {
        case "app": label = "Antigravity App"
        case "ide": label = "Antigravity IDE"
        case "plugin": label = "ACP Plugin"
        case "agy": label = "CLI (agy)"
        default: label = "全部 4 宿主"
        }
        smartSwitchBtn.title = "  一键智能热切 · \(label)"
    }

    func apply(payload: NSDictionary) {
        guard isViewLoaded else { return }

        let healthy = (payload["healthyCount"] as? Int) ?? 0
        let total = (payload["totalCount"] as? Int) ?? 0
        let isRefreshing = (payload["isRefreshing"] as? Bool) ?? false
        headerSubLabel.stringValue = isRefreshing
            ? "正在同步配额…"
            : (total == 0 ? "独立存储 · 待添加账号" : "账号池 \(healthy)/\(total) 可用")

        activeEmailLabel.stringValue = (payload["activeEmail"] as? String) ?? "尚未绑定账号"
        let tier = (payload["activeTier"] as? String) ?? "FREE"
        activeTierPill.configure(text: tier, color: tierColor(for: tier))

        geminiDualMeter.update(
            p5: payload["activeG5h"] as? Int,
            r5: (payload["activeG5hReset"] as? String) ?? "",
            p7: payload["activeG7d"] as? Int,
            r7: (payload["activeG7dReset"] as? String) ?? ""
        )
        claudeDualMeter.update(
            p5: payload["activeC5h"] as? Int,
            r5: (payload["activeC5hReset"] as? String) ?? "",
            p7: payload["activeC7d"] as? Int,
            r7: (payload["activeC7dReset"] as? String) ?? ""
        )

        // Update host chip status dots in-place (zero flicker!)
        let hosts = (payload["hosts"] as? [[String: Any]]) ?? []
        for h in hosts {
            let raw = (h["rawValue"] as? String) ?? ""
            let running = (h["running"] as? Bool) ?? false
            let installed = (h["installed"] as? Bool) ?? false
            let email = (h["email"] as? String) ?? ""
            hostChips[raw]?.updateStatus(running: running, installed: installed, email: email)
        }

        // Update accounts list only when signature changes (zero flicker!)
        let accounts = (payload["accounts"] as? [[String: Any]]) ?? []
        let sig = accounts.map { acc in
            "\(acc["id"] ?? "")|\(acc["isActive"] ?? false)|\(acc["g5h"] ?? -1)|\(acc["g7d"] ?? -1)|\(acc["c5h"] ?? -1)|\(acc["c7d"] ?? -1)"
        }.joined(separator: ";")

        if sig != lastAccountsSignature || accountsListStack.arrangedSubviews.isEmpty {
            lastAccountsSignature = sig
            accountsListStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            if accounts.isEmpty {
                let empty = NSTextField(labelWithString: "暂无可用账号，请在主窗口点击「+」添加")
                empty.font = .systemFont(ofSize: 11)
                empty.textColor = .tertiaryLabelColor
                accountsListStack.addArrangedSubview(empty)
            } else {
                for item in accounts {
                    let id = (item["id"] as? String) ?? ""
                    let email = (item["email"] as? String) ?? ""
                    let accTier = (item["tier"] as? String) ?? "FREE"
                    let isActive = (item["isActive"] as? Bool) ?? false
                    let g5 = item["g5h"] as? Int
                    let g7 = item["g7d"] as? Int
                    let c5 = item["c5h"] as? Int
                    let c7 = item["c7d"] as? Int
                    let row = OneClickAccountRow(
                        email: email,
                        tier: accTier,
                        tierColor: tierColor(for: accTier),
                        isActive: isActive,
                        g5: g5, g7: g7,
                        c5: c5, c7: c7
                    ) { [weak self] in
                        guard let self else { return }
                        self.onSwitchAccount?(id, self.selectedTargetHost)
                    }
                    accountsListStack.addArrangedSubview(row)
                    row.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
                }
            }
        }

        // Telemetry
        kpiTokens.update(value: (payload["todayTokens"] as? String) ?? "0")
        kpiCache.update(value: (payload["todayCacheRate"] as? String) ?? "0.0%")
        kpiSpeed.update(value: (payload["todayTps"] as? String) ?? "0.0 tok/s")
        kpiTurns.update(value: (payload["todayTurns"] as? String) ?? "0 轮")

        if let ratios = payload["hourlyRatios"] as? [Double] {
            sparkbarView.update(ratios: ratios)
        }

        let topModels = (payload["topModels"] as? [[String: Any]]) ?? []
        let modelsSig = topModels.map { "\($0["name"] ?? "")|\($0["tokens"] ?? "")" }.joined(separator: ";")
        if modelsSig != lastModelsSignature || topModelsStack.arrangedSubviews.isEmpty {
            lastModelsSignature = modelsSig
            topModelsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            let mHeader = NSTextField(labelWithString: "今日主力模型")
            mHeader.font = .systemFont(ofSize: 11, weight: .semibold)
            mHeader.textColor = .secondaryLabelColor
            topModelsStack.addArrangedSubview(mHeader)

            if topModels.isEmpty {
                let empty = NSTextField(labelWithString: "今日暂无模型调用记录")
                empty.font = .systemFont(ofSize: 11)
                empty.textColor = .tertiaryLabelColor
                topModelsStack.addArrangedSubview(empty)
            } else {
                for m in topModels.prefix(3) {
                    let name = (m["name"] as? String) ?? ""
                    let tokens = (m["tokens"] as? String) ?? ""
                    let ratio = (m["ratio"] as? Double) ?? 0
                    let row = CapsuleMeterNSView(title: name, color: .systemBlue, customValueText: tokens)
                    row.update(percent: Int((ratio * 100.0).rounded()), customText: tokens)
                    topModelsStack.addArrangedSubview(row)
                    row.widthAnchor.constraint(equalToConstant: contentWidth - 24).isActive = true
                }
            }
        }
    }

    private func tierColor(for tier: String) -> NSColor {
        switch tier.uppercased() {
        case "ULTRA": return .systemPurple
        case "PRO": return .systemBlue
        case "ENTERPRISE": return .systemTeal
        default: return .secondaryLabelColor
        }
    }

    @objc private func modeChanged() {
        let showTelemetry = modeSegment.selectedSegment == 1
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.allowsImplicitAnimation = true
            self.quickSwitchView.isHidden = showTelemetry
            self.telemetryView.isHidden = !showTelemetry
            self.view.layoutSubtreeIfNeeded()
        }
    }

    @objc private func handleRefresh() {
        refreshBtn.wantsLayer = true
        if let layer = refreshBtn.layer {
            let cx = refreshBtn.bounds.midX
            let cy = refreshBtn.bounds.midY
            let anim = CAKeyframeAnimation(keyPath: "transform")
            let steps = 16
            anim.values = (0...steps).map { idx -> NSValue in
                let angle = -CGFloat(idx) / CGFloat(steps) * CGFloat.pi * 2.0
                var t = CATransform3DIdentity
                t = CATransform3DTranslate(t, cx, cy, 0)
                t = CATransform3DRotate(t, angle, 0, 0, 1)
                t = CATransform3DTranslate(t, -cx, -cy, 0)
                return NSValue(caTransform3D: t)
            }
            anim.duration = 0.55
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(anim, forKey: "centerSpin")
        }
        onRefresh?()
    }

    @objc private func handleOpenMain() { onOpenMain?() }
    @objc private func handleSmartSwitch() { onSmartSwitch?(selectedTargetHost) }
    @objc private func handleQuit() { onQuit?() }
}

// MARK: - AppKit Helper Subcomponents

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private func quotaNSColor(for pct: Int) -> NSColor {
    if pct >= 50 { return .systemGreen }
    if pct >= 20 { return .systemOrange }
    return .systemRed
}

private final class PillBadgeNSView: NSView {
    private let label = NSTextField(labelWithString: "FREE")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 7
        label.font = .monospacedSystemFont(ofSize: 9.5, weight: .bold)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(text: String, color: NSColor) {
        label.stringValue = text
        label.textColor = color
        layer?.backgroundColor = color.withAlphaComponent(0.16).cgColor
    }
}

private final class DualWindowMeterNSView: NSView {
    private let row5h = WindowMiniBarNSView(tag: "5h")
    private let row7d = WindowMiniBarNSView(tag: "7d")

    init(poolName: String, symbol: String, tint: NSColor) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.04).cgColor

        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: poolName) ?? NSImage())
        icon.contentTintColor = tint
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        let title = NSTextField(labelWithString: poolName)
        title.font = .systemFont(ofSize: 11, weight: .semibold)

        let header = NSStackView(views: [icon, title, NSView()])
        header.orientation = .horizontal
        header.spacing = 5
        header.alignment = .centerY

        let stack = NSStackView(views: [header, row5h, row7d])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 7, left: 9, bottom: 7, right: 9)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            row5h.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -18),
            row7d.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -18)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(p5: Int?, r5: String, p7: Int?, r7: String) {
        row5h.update(percent: p5, reset: r5)
        row7d.update(percent: p7, reset: r7)
    }

    private final class WindowMiniBarNSView: NSView {
        private let tagBadge = PillBadgeNSView()
        private let track = NSView()
        private let fill = NSView()
        private var fillWidth: NSLayoutConstraint!
        private let pctLabel = NSTextField(labelWithString: "—")
        private let resetLabel = NSTextField(labelWithString: "—")

        init(tag: String) {
            super.init(frame: .zero)
            tagBadge.configure(text: tag, color: .secondaryLabelColor)

            track.wantsLayer = true
            track.layer?.cornerRadius = 2.5
            track.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
            track.translatesAutoresizingMaskIntoConstraints = false

            fill.wantsLayer = true
            fill.layer?.cornerRadius = 2.5
            fill.translatesAutoresizingMaskIntoConstraints = false
            track.addSubview(fill)
            fillWidth = fill.widthAnchor.constraint(equalToConstant: 0)

            pctLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .bold)
            pctLabel.alignment = .right
            pctLabel.translatesAutoresizingMaskIntoConstraints = false

            resetLabel.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)
            resetLabel.textColor = .secondaryLabelColor
            resetLabel.alignment = .right
            resetLabel.translatesAutoresizingMaskIntoConstraints = false

            let row = NSStackView(views: [tagBadge, track, pctLabel, resetLabel])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6
            row.translatesAutoresizingMaskIntoConstraints = false
            addSubview(row)

            NSLayoutConstraint.activate([
                row.topAnchor.constraint(equalTo: topAnchor),
                row.bottomAnchor.constraint(equalTo: bottomAnchor),
                row.leadingAnchor.constraint(equalTo: leadingAnchor),
                row.trailingAnchor.constraint(equalTo: trailingAnchor),
                track.heightAnchor.constraint(equalToConstant: 5),
                fill.topAnchor.constraint(equalTo: track.topAnchor),
                fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
                fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
                fillWidth,
                pctLabel.widthAnchor.constraint(equalToConstant: 32),
                resetLabel.widthAnchor.constraint(equalToConstant: 42)
            ])
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func update(percent: Int?, reset: String) {
            if let pct = percent, pct >= 0 {
                let clamped = min(max(pct, 0), 100)
                let color = quotaNSColor(for: clamped)
                tagBadge.configure(text: tagBadge.subviews.compactMap { ($0 as? NSTextField)?.stringValue }.first ?? "5h", color: color)
                pctLabel.stringValue = "\(clamped)%"
                pctLabel.textColor = color
                fill.layer?.backgroundColor = color.cgColor
                let maxW = max(track.bounds.width, 180)
                let targetW = clamped > 0 ? max(5, maxW * CGFloat(clamped) / 100.0) : 0
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.30
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.fillWidth.animator().constant = targetW
                }
            } else {
                pctLabel.stringValue = "—"
                pctLabel.textColor = .tertiaryLabelColor
                fillWidth.constant = 0
            }
            resetLabel.stringValue = reset.isEmpty ? "—" : reset
        }
    }
}

private final class HostChipButton: NSView {
    private let rawValue: String
    private let onSelect: (String) -> Void
    private let dot = NSView()
    private let label = NSTextField(labelWithString: "")
    private var isSelected = false

    init(rawValue: String, title: String, onSelect: @escaping (String) -> Void) {
        self.rawValue = rawValue
        self.onSelect = onSelect
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.borderWidth = 1

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = (rawValue == "all" ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false

        label.stringValue = title
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.alignment = .center

        let stack = NSStackView(views: [dot, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelected(_ selected: Bool) {
        isSelected = selected
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            if selected {
                self.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.20).cgColor
                self.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.70).cgColor
                self.label.textColor = .controlAccentColor
            } else {
                self.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
                self.layer?.borderColor = NSColor.clear.cgColor
                self.label.textColor = .labelColor
            }
        }
    }

    func updateStatus(running: Bool, installed: Bool, email: String) {
        dot.layer?.backgroundColor = (running ? NSColor.systemGreen : (installed ? NSColor.systemBlue : NSColor.tertiaryLabelColor)).cgColor
        toolTip = email.isEmpty ? (running ? "运行中" : (installed ? "已安装" : "未检测")) : "当前：\(email)"
    }

    override func mouseUp(with event: NSEvent) {
        onSelect(rawValue)
    }
}

private final class OneClickAccountRow: NSView {
    private let onClick: () -> Void
    private let isActive: Bool
    private var trackingArea: NSTrackingArea?

    init(
        email: String,
        tier: String,
        tierColor: NSColor,
        isActive: Bool,
        g5: Int?, g7: Int?,
        c5: Int?, c7: Int?,
        onClick: @escaping () -> Void
    ) {
        self.onClick = onClick
        self.isActive = isActive
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = isActive ? 1.0 : 0.5
        layer?.borderColor = isActive
            ? NSColor.systemGreen.withAlphaComponent(0.55).cgColor
            : NSColor.labelColor.withAlphaComponent(0.08).cgColor
        layer?.backgroundColor = isActive
            ? NSColor.systemGreen.withAlphaComponent(0.09).cgColor
            : NSColor.labelColor.withAlphaComponent(0.04).cgColor

        let check = NSImageView(image: NSImage(
            systemSymbolName: isActive ? "checkmark.circle.fill" : "bolt.circle",
            accessibilityDescription: nil
        ) ?? NSImage())
        check.contentTintColor = isActive ? .systemGreen : .secondaryLabelColor
        check.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)

        let emailLbl = NSTextField(labelWithString: email)
        emailLbl.font = .systemFont(ofSize: 11.5, weight: .semibold)
        emailLbl.lineBreakMode = .byTruncatingMiddle

        let tierPill = PillBadgeNSView()
        tierPill.configure(text: tier, color: tierColor)

        let topRow = NSStackView(views: [check, emailLbl, NSView(), tierPill])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 6

        let gBadge = Self.makeWindowSummary(prefix: "G", p5: g5, p7: g7, tint: .systemBlue)
        let cBadge = Self.makeWindowSummary(prefix: "C", p5: c5, p7: c7, tint: .systemOrange)
        let quotaRow = NSStackView(views: [gBadge, cBadge, NSView()])
        quotaRow.orientation = .horizontal
        quotaRow.alignment = .centerY
        quotaRow.spacing = 8

        let col = NSStackView(views: [topRow, quotaRow])
        col.orientation = .vertical
        col.alignment = .leading
        col.spacing = 4
        col.edgeInsets = NSEdgeInsets(top: 7, left: 10, bottom: 7, right: 10)
        col.translatesAutoresizingMaskIntoConstraints = false
        addSubview(col)
        NSLayoutConstraint.activate([
            col.topAnchor.constraint(equalTo: topAnchor),
            col.bottomAnchor.constraint(equalTo: bottomAnchor),
            col.leadingAnchor.constraint(equalTo: leadingAnchor),
            col.trailingAnchor.constraint(equalTo: trailingAnchor),
            topRow.widthAnchor.constraint(equalTo: col.widthAnchor, constant: -20)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private static func makeWindowSummary(prefix: String, p5: Int?, p7: Int?, tint: NSColor) -> NSTextField {
        let s5 = (p5 ?? -1) >= 0 ? "\(p5!)%" : "—"
        let s7 = (p7 ?? -1) >= 0 ? "\(p7!)%" : "—"
        let lbl = NSTextField(labelWithString: "\(prefix)  5h \(s5) · 7d \(s7)")
        lbl.font = .monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        lbl.textColor = tint
        return lbl
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            self.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            self.layer?.backgroundColor = self.isActive
                ? NSColor.systemGreen.withAlphaComponent(0.09).cgColor
                : NSColor.labelColor.withAlphaComponent(0.04).cgColor
        }
    }

    override func mouseUp(with event: NSEvent) {
        onClick()
    }
}

private final class CapsuleMeterNSView: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "0%")
    private let trackView = NSView()
    private let fillView = NSView()
    private var fillWidthConstraint: NSLayoutConstraint!

    init(title: String, color: NSColor, customValueText: String? = nil) {
        super.init(frame: .zero)
        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingMiddle

        valueLabel.stringValue = customValueText ?? "0%"
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        valueLabel.textColor = .labelColor

        let row = NSStackView(views: [titleLabel, NSView(), valueLabel])
        row.orientation = .horizontal
        row.alignment = .centerY

        trackView.wantsLayer = true
        trackView.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
        trackView.layer?.cornerRadius = 3
        trackView.translatesAutoresizingMaskIntoConstraints = false

        fillView.wantsLayer = true
        fillView.layer?.backgroundColor = color.cgColor
        fillView.layer?.cornerRadius = 3
        fillView.translatesAutoresizingMaskIntoConstraints = false
        trackView.addSubview(fillView)

        fillWidthConstraint = fillView.widthAnchor.constraint(equalToConstant: 4)
        NSLayoutConstraint.activate([
            trackView.heightAnchor.constraint(equalToConstant: 6),
            fillView.topAnchor.constraint(equalTo: trackView.topAnchor),
            fillView.bottomAnchor.constraint(equalTo: trackView.bottomAnchor),
            fillView.leadingAnchor.constraint(equalTo: trackView.leadingAnchor),
            fillWidthConstraint
        ])

        let stack = NSStackView(views: [row, trackView])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.widthAnchor.constraint(equalTo: stack.widthAnchor),
            trackView.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(percent: Int, customText: String? = nil) {
        let clamped = min(max(percent, 0), 100)
        valueLabel.stringValue = customText ?? "\(clamped)%"
        let maxW: CGFloat = max(trackView.bounds.width, 312)
        let targetW = max(clamped > 0 ? 6 : 0, maxW * CGFloat(clamped) / 100.0)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.fillWidthConstraint.animator().constant = targetW
        }
    }
}

private final class MiniKPITile: NSGlassEffectView {
    private let valueLabel = NSTextField(labelWithString: "0")

    init(title: String, symbol: String, tint: NSColor) {
        super.init(frame: .zero)
        style = .regular
        cornerRadius = 12

        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage())
        icon.contentTintColor = tint
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        let titleLbl = NSTextField(labelWithString: title)
        titleLbl.font = .systemFont(ofSize: 10.5, weight: .medium)
        titleLbl.textColor = .secondaryLabelColor

        let top = NSStackView(views: [icon, titleLbl, NSView()])
        top.orientation = .horizontal
        top.spacing = 5
        top.alignment = .centerY

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .bold)
        valueLabel.textColor = .labelColor

        let col = NSStackView(views: [top, valueLabel])
        col.orientation = .vertical
        col.alignment = .leading
        col.spacing = 4
        col.edgeInsets = NSEdgeInsets(top: 9, left: 11, bottom: 9, right: 11)
        contentView = col
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(value: String) {
        valueLabel.stringValue = value
    }
}

private final class Mini24hSparkbarView: NSView {
    private var barViews: [NSView] = []
    private var heightConstraints: [NSLayoutConstraint] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.alignment = .bottom
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        for _ in 0..<24 {
            let bar = NSView()
            bar.wantsLayer = true
            bar.layer?.cornerRadius = 2.5
            bar.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.75).cgColor
            bar.translatesAutoresizingMaskIntoConstraints = false
            let hc = bar.heightAnchor.constraint(equalToConstant: 4)
            hc.isActive = true
            barViews.append(bar)
            heightConstraints.append(hc)
            stack.addArrangedSubview(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(ratios: [Double]) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            for i in 0..<min(ratios.count, 24) {
                let r = min(max(ratios[i], 0), 1)
                let h = r > 0.01 ? max(6, CGFloat(r) * 64.0) : 3
                self.heightConstraints[i].animator().constant = h
                self.barViews[i].layer?.backgroundColor = (r > 0.01 ? NSColor.systemBlue : NSColor.labelColor.withAlphaComponent(0.14)).cgColor
            }
        }
    }
}
