import AntigravityCore
import AppKit
import Observation

/// Pure AppKit macOS Menu Bar Controller:
/// - `NSStatusItem` displaying explicit Gemini & Claude dual-pool meters
/// - Left-click toggles native macOS `NSPopover` (`MenuBarPopoverViewController`)
/// - Right-click opens native macOS `NSMenu` with section headers, subtitles & per-host submenus
@MainActor
final class MenuBarController: NSObject {
    private let store: AppStore
    private let onOpenMainWindow: () -> Void
    private var statusItem: NSStatusItem?
    private var glassPanel: MenuBarGlassPanel?
    private var popoverVC: MenuBarPopoverViewController?
    private var appearanceObservation: NSKeyValueObservation?
    private var isObserving = true
    private var lastObservedPopTrigger = 0

    init(store: AppStore, onOpenMainWindow: @escaping () -> Void) {
        self.store = store
        self.onOpenMainWindow = onOpenMainWindow
        super.init()
        startObservingStore()
    }

    private func startObservingStore() {
        syncFromStore()
        withObservationTracking {
            _ = store.config.menuBarEnabled
            _ = store.config.menuBarIconStyle
            _ = store.config.quotaDisplayWindow
            _ = store.config.maskAccountInfo
            _ = store.isRefreshingAll
            _ = store.switchingHost
            _ = store.accounts
            _ = store.hostStatuses
            _ = store.lastRefreshDate
            _ = store.activeLowQuotaAlert
            _ = store.lowQuotaCountdownRemaining
            _ = store.lowQuotaPanelPopTrigger
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.startObservingStore()
            }
        }
    }

    private func syncFromStore() {
        setMenuBarEnabled(store.config.menuBarEnabled)
        updateStatusBarButton()

        if store.lowQuotaPanelPopTrigger != lastObservedPopTrigger {
            lastObservedPopTrigger = store.lowQuotaPanelPopTrigger
            if store.activeLowQuotaAlert != nil, !store.config.notchAlertEnabled {
                presentPopoverForLowQuotaAlert()
            }
        }
    }

    private func presentPopoverForLowQuotaAlert() {
        if store.config.menuBarEnabled {
            installStatusItemIfNeeded()
            if let glassPanel, let button = statusItem?.button {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                popoverVC?.refreshContent()
                glassPanel.show(below: button, suppressAutoCloseDuration: 0.45)
                return
            }
        }
        onOpenMainWindow()
    }

    private func setMenuBarEnabled(_ enabled: Bool) {
        if enabled {
            installStatusItemIfNeeded()
        } else {
            glassPanel?.closePanel()
            appearanceObservation?.invalidate()
            appearanceObservation = nil
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    private func installStatusItemIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            appearanceObservation?.invalidate()
            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.updateStatusBarButton()
                }
            }
        }
        statusItem = item

        let vc = MenuBarPopoverViewController(
            store: store,
            onOpenMain: { [weak self] in
                self?.glassPanel?.closePanel()
                self?.onOpenMainWindow()
            },
            onOpenSettings: { [weak self] in
                self?.glassPanel?.closePanel()
                self?.store.selectedSection = .settings
                self?.onOpenMainWindow()
            },
            onQuit: { [weak self] in
                self?.glassPanel?.closePanel()
                self?.store.stopBackgroundServices()
                NSApplication.shared.terminate(nil)
            }
        )
        popoverVC = vc
        glassPanel = MenuBarGlassPanel(contentViewController: vc, size: NSSize(width: 344, height: 596))
    }

    // MARK: - Status Item Rendering

    private func makeRenderContext(isDark: Bool) -> MenuBarStatusIconRenderer.RenderContext {
        let active = store.primaryActiveAccount
        let window = store.config.quotaDisplayWindow
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        // Active account first, followed by highest-quota healthy standby accounts
        var orderedAccounts: [Account] = []
        if let active {
            orderedAccounts.append(active)
        }
        for acc in store.healthyAccountsSorted where acc.id != active?.id {
            orderedAccounts.append(acc)
        }
        let slots: [MenuBarStatusIconRenderer.AccountQuotaSlot] = orderedAccounts.prefix(3).map { acc in
            let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
            let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
            let initial = acc.email.first.map { String($0).uppercased() } ?? "A"
            return MenuBarStatusIconRenderer.AccountQuotaSlot(
                shortLabel: initial,
                geminiPercent: gs.percent(for: window),
                claudePercent: cs.percent(for: window),
                isActive: acc.id == active?.id
            )
        }

        return MenuBarStatusIconRenderer.RenderContext(
            geminiPercent: gSnap.percent(for: window),
            claudePercent: cSnap.percent(for: window),
            geminiFiveHour: gSnap.fiveHourPercent,
            geminiWeekly: gSnap.weeklyPercent,
            claudeFiveHour: cSnap.fiveHourPercent,
            claudeWeekly: cSnap.weeklyPercent,
            healthyCount: store.healthyAccountCount,
            totalCount: store.accounts.count,
            fleetAvgGemini: store.accounts.isEmpty ? nil : store.avgGeminiPercentage,
            fleetAvgClaude: store.accounts.isEmpty ? nil : store.avgClaudePercentage,
            topAccounts: slots,
            hasAccounts: !store.accounts.isEmpty,
            isDarkAppearance: isDark
        )
    }

    private func updateStatusBarButton() {
        guard let button = statusItem?.button else { return }

        let active = store.primaryActiveAccount
        let window = store.config.quotaDisplayWindow
        let isDarkMenuBar = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let renderCtx = makeRenderContext(isDark: isDarkMenuBar)

        if let switching = store.switchingHost {
            button.image = symbolTemplateImage("bolt.fill", pointSize: 13)
            button.attributedTitle = makeMenuBarAttributedTitle(" \(switching.displayName)")
        } else if let active, active.isRestricted {
            button.image = symbolTemplateImage("exclamationmark.shield.fill", pointSize: 13)
            button.attributedTitle = makeMenuBarAttributedTitle(active.banned ? " 封禁" : " 受限")
        } else if let alert = store.activeLowQuotaAlert {
            button.image = symbolTemplateImage("exclamationmark.triangle.fill", pointSize: 13)
            if let sec = store.lowQuotaCountdownRemaining, alert.autoSwitchEnabled, alert.recommendedCandidate != nil {
                button.attributedTitle = makeMenuBarAttributedTitle(" \(sec)s")
            } else {
                let minPct = alert.breaches.map(\.currentPercent).min() ?? 0
                button.attributedTitle = makeMenuBarAttributedTitle(" \(AppFormatters.quotaPercent(minPct))!")
            }
        } else if store.isRefreshingAll {
            button.image = symbolTemplateImage("arrow.trianglehead.2.clockwise", pointSize: 13)
            button.attributedTitle = makeMenuBarAttributedTitle("")
        } else {
            let presentation = MenuBarStatusIconRenderer.render(
                style: store.config.menuBarIconStyle,
                context: renderCtx
            )
            button.image = presentation.image
            button.attributedTitle = makeMenuBarAttributedTitle(presentation.title)
        }

        // Rich multi-account hover tooltip
        var lines = ["Antigravity Manager · \(store.healthyAccountCount)/\(store.accounts.count) 账号可用 · 显示周期 \(window.displayName)"]
        if let reason = active?.restrictionReason {
            lines.append("⚠ 当前账号受限：\(reason)")
        }
        let healthy = store.healthyAccountsSorted
        if !healthy.isEmpty {
            lines.append("— 账号余量（G 5h/7d · C 5h/7d）—")
            for acc in healthy.prefix(6) {
                let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                let mark = acc.id == active?.id ? "● " : "○ "
                let mail = store.menuBarDisplayEmail(acc.email)
                lines.append("\(mark)\(mail)  G \(AppFormatters.quotaPercent(gs.fiveHourPercent))/\(AppFormatters.quotaPercent(gs.weeklyPercent))  C \(AppFormatters.quotaPercent(cs.fiveHourPercent))/\(AppFormatters.quotaPercent(cs.weeklyPercent))")
            }
            if healthy.count > 6 {
                lines.append("… 另有 \(healthy.count - 6) 个可用账号")
            }
        }
        lines.append("左键打开控制中心 · 右键快速切号与切换样式")
        button.toolTip = lines.joined(separator: "\n")
    }

    private func makeMenuBarAttributedTitle(_ text: String) -> NSAttributedString {
        guard !text.isEmpty else { return NSAttributedString(string: "") }
        return NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .baselineOffset: 0.4
            ]
        )
    }

    private func symbolTemplateImage(_ symbolName: String, pointSize: CGFloat) -> NSImage? {
        MenuBarStatusIconRenderer.symbolTemplateImage(symbolName, pointSize: pointSize)
    }

    // MARK: - Click Handling

    @objc private func handleStatusBarClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            glassPanel?.closePanel()
            showQuickContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let glassPanel, let button = statusItem?.button else { return }
        if glassPanel.isShown {
            glassPanel.closePanel()
        } else {
            popoverVC?.refreshContent()
            glassPanel.show(below: button)
        }
    }

    // MARK: - Native Right-Click Context Menu

    private func showQuickContextMenu() {
        guard let button = statusItem?.button, let item = statusItem else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false

        let active = store.primaryActiveAccount
        let headerTitle = store.isSplitHostBound
            ? "多宿主分绑中 · \(store.runningHostsCount) 运行"
            : "当前活跃 · \(store.menuBarDisplayEmail(active?.email) ?? "未绑定账号")"
        menu.addItem(.sectionHeader(title: headerTitle))

        let smartItem = NSMenuItem(title: "一键智能热切全部宿主", action: #selector(contextSmartSwitch), keyEquivalent: "")
        smartItem.target = self
        smartItem.image = symbolTemplateImage("bolt.fill", pointSize: 13)
        smartItem.isEnabled = store.recommendation != nil && store.switchingHost == nil
        if let rec = store.recommendation {
            smartItem.subtitle = "推荐 \(store.menuBarDisplayEmail(rec.account.email)) · \(rec.reason)"
        }
        menu.addItem(smartItem)

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "按宿主切换"))

        let healthy = store.healthyAccountsSorted
        for host in TargetHost.individualHosts {
            let status = store.hostStatus(for: host)
            let installed = status?.installed == true
            let running = status?.running == true

            let hostItem = NSMenuItem(title: host.fullTitle, action: nil, keyEquivalent: "")
            hostItem.image = AppIconResolver.icon(for: host, size: 16)
            let stateLabel = running ? "运行中" : (installed ? "已安装" : "未检测到")
            hostItem.subtitle = store.menuBarDisplayEmail(status?.activeEmail).map { "\($0) · \(stateLabel)" } ?? stateLabel
            hostItem.isEnabled = installed && !healthy.isEmpty

            if installed && !healthy.isEmpty {
                let sub = NSMenu()
                let currentEmail = status?.activeEmail?.lowercased()
                for acc in healthy.prefix(12) {
                    let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                    let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                    let accItem = NSMenuItem(title: store.menuBarDisplayEmail(acc.email), action: #selector(contextSwitchSingleHost(_:)), keyEquivalent: "")
                    accItem.target = self
                    accItem.representedObject = HostSwitchPayload(accountId: acc.id, host: host)
                    accItem.subtitle = "\(acc.tier.rawValue) · G \(AppFormatters.quotaPercent(gs.fiveHourPercent))/\(AppFormatters.quotaPercent(gs.weeklyPercent)) · C \(AppFormatters.quotaPercent(cs.fiveHourPercent))/\(AppFormatters.quotaPercent(cs.weeklyPercent))"
                    accItem.state = (currentEmail == acc.email.lowercased()) ? .on : .off
                    sub.addItem(accItem)
                }
                hostItem.submenu = sub
            }
            menu.addItem(hostItem)
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "切换全部宿主至账号"))

        if healthy.isEmpty {
            let emptyItem = NSMenuItem(title: "暂无可用账号", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for acc in healthy.prefix(10) {
                let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                let accItem = NSMenuItem(title: store.menuBarDisplayEmail(acc.email), action: #selector(contextSwitchAccount(_:)), keyEquivalent: "")
                accItem.target = self
                accItem.representedObject = acc.id
                accItem.subtitle = "\(acc.tier.rawValue) · G \(AppFormatters.quotaPercent(gs.fiveHourPercent))/\(AppFormatters.quotaPercent(gs.weeklyPercent)) · C \(AppFormatters.quotaPercent(cs.fiveHourPercent))/\(AppFormatters.quotaPercent(cs.weeklyPercent))"
                accItem.state = (!store.isSplitHostBound && acc.id == active?.id) ? .on : .off
                accItem.isEnabled = store.switchingHost == nil
                menu.addItem(accItem)
            }
        }

        menu.addItem(.separator())

        let currentWindow = store.config.quotaDisplayWindow
        let windowMenuItem = NSMenuItem(title: "余量显示周期", action: nil, keyEquivalent: "")
        windowMenuItem.image = symbolTemplateImage("clock.badge.checkmark", pointSize: 13)
        windowMenuItem.subtitle = currentWindow.displayName
        let windowSubmenu = NSMenu()
        for window in QuotaDisplayWindow.allCases {
            let mItem = NSMenuItem(title: window.displayName, action: #selector(contextSelectQuotaDisplayWindow(_:)), keyEquivalent: "")
            mItem.target = self
            mItem.representedObject = window.rawValue
            mItem.subtitle = window.subtitle
            mItem.state = (window == currentWindow) ? .on : .off
            windowSubmenu.addItem(mItem)
        }
        windowMenuItem.submenu = windowSubmenu
        menu.addItem(windowMenuItem)

        let styleMenuItem = NSMenuItem(title: "菜单栏显示样式", action: nil, keyEquivalent: "")
        styleMenuItem.image = symbolTemplateImage("menubar.rectangle", pointSize: 13)
        styleMenuItem.subtitle = store.config.menuBarIconStyle.displayName
        let styleSubmenu = NSMenu()
        let isDarkMenu = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let previewCtx = store.accounts.isEmpty
            ? MenuBarStatusIconRenderer.RenderContext.preview(isDarkAppearance: isDarkMenu)
            : makeRenderContext(isDark: isDarkMenu)
        for style in MenuBarIconStyle.allCases {
            let mItem = NSMenuItem(title: style.displayName, action: #selector(contextSelectIconStyle(_:)), keyEquivalent: "")
            mItem.target = self
            mItem.representedObject = style.rawValue
            mItem.subtitle = style.subtitle
            mItem.state = (style == store.config.menuBarIconStyle) ? .on : .off
            mItem.image = MenuBarStatusIconRenderer.render(style: style, context: previewCtx).image
            styleSubmenu.addItem(mItem)
        }
        styleMenuItem.submenu = styleSubmenu
        menu.addItem(styleMenuItem)

        let maskItem = NSMenuItem(title: "账号隐私打码", action: #selector(contextTogglePrivacyMask), keyEquivalent: "")
        maskItem.target = self
        maskItem.image = symbolTemplateImage(store.isAccountMasked ? "eye.slash.fill" : "eye", pointSize: 13)
        maskItem.state = store.isAccountMasked ? .on : .off
        menu.addItem(maskItem)

        let refreshItem = NSMenuItem(title: "刷新全部配额", action: #selector(contextRefresh), keyEquivalent: "r")
        refreshItem.target = self
        refreshItem.image = symbolTemplateImage("arrow.clockwise", pointSize: 13)
        refreshItem.isEnabled = !store.isRefreshingAll
        menu.addItem(refreshItem)

        let openItem = NSMenuItem(title: "打开 Antigravity Manager", action: #selector(contextOpenMain), keyEquivalent: "")
        openItem.target = self
        openItem.image = symbolTemplateImage("macwindow", pointSize: 13)
        menu.addItem(openItem)

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(contextOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = symbolTemplateImage("gearshape", pointSize: 13)
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 Antigravity Manager", action: #selector(contextQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        button.performClick(nil)
        item.menu = nil
    }

    @objc private func contextSmartSwitch() {
        Task { await store.smartSwitch(target: .all) }
    }

    @objc private func contextSwitchAccount(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, !id.isEmpty else { return }
        Task { await store.switchAccount(id: id, target: .all) }
    }

    @objc private func contextSwitchSingleHost(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? HostSwitchPayload else { return }
        Task { await store.switchAccount(id: payload.accountId, target: payload.host) }
    }

    @objc private func contextSelectQuotaDisplayWindow(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let window = QuotaDisplayWindow(rawValue: raw) else { return }
        store.updateConfig { $0.quotaDisplayWindow = window }
    }

    @objc private func contextSelectIconStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = MenuBarIconStyle(rawValue: raw) else { return }
        store.updateConfig { $0.menuBarIconStyle = style }
    }

    @objc private func contextTogglePrivacyMask() {
        store.toggleAccountMasking(showToast: false)
    }

    @objc private func contextRefresh() {
        Task { await store.refreshAllQuotas() }
    }

    @objc private func contextOpenMain() {
        onOpenMainWindow()
    }

    @objc private func contextOpenSettings() {
        store.selectedSection = .settings
        onOpenMainWindow()
    }

    @objc private func contextQuit() {
        store.stopBackgroundServices()
        NSApplication.shared.terminate(nil)
    }
}

private final class HostSwitchPayload: NSObject {
    let accountId: String
    let host: TargetHost

    init(accountId: String, host: TargetHost) {
        self.accountId = accountId
        self.host = host
    }
}
