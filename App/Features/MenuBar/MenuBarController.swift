import AntigravityCore
import AppKit
import Observation
import SwiftUI

/// 原生 macOS 26 菜单栏控制器（参考 ClaudeBar 交互与浮窗架构）：
/// - 状态栏展示模板品牌图标 + 双池微轨仪（Gemini / Claude 实时余量）与 12pt 系统等宽数字
/// - 左键展开无尖角悬浮毛玻璃面板 `MenuBarPanel`（动态高度自适应，支持 Esc / 点击外部 / 切换空间关闭）
/// - 右键展示原生 macOS 分组菜单（支持 `NSMenuItem.sectionHeader`、`subtitle` 与单宿主子菜单）
@MainActor
final class MenuBarController: NSObject {
    private let store: AppStore
    private let onOpenMainWindow: () -> Void
    private var statusItem: NSStatusItem?
    private var panel: MenuBarPanel?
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
                presentPanelForLowQuotaAlert()
            }
        }
    }

    private func presentPanelForLowQuotaAlert() {
        if store.config.menuBarEnabled {
            installStatusItemIfNeeded()
            if let panel, let button = statusItem?.button {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                if panel.isShown {
                    panel.bringToFront(suppressAutoCloseDuration: 0.45)
                } else {
                    panel.show(below: button, suppressAutoCloseDuration: 0.45)
                }
                return
            }
        }
        onOpenMainWindow()
    }

    private func setMenuBarEnabled(_ enabled: Bool) {
        if enabled {
            installStatusItemIfNeeded()
        } else {
            panel?.close()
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
        }
        statusItem = item

        let floatingPanel = MenuBarPanel()
        floatingPanel.setContent { [weak self] in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(
                MenuBarPopoverView(
                    onOpenMain: { [weak self] in
                        self?.panel?.close()
                        self?.onOpenMainWindow()
                    },
                    onOpenSettings: { [weak self] in
                        self?.panel?.close()
                        self?.store.selectedSection = .settings
                        self?.onOpenMainWindow()
                    },
                    onClose: { [weak self] in
                        self?.panel?.close()
                    },
                    onQuit: { [weak self] in
                        self?.panel?.close()
                        self?.store.stopBackgroundServices()
                        NSApplication.shared.terminate(nil)
                    }
                )
                .environment(self.store)
            )
        }
        panel = floatingPanel
    }

    // MARK: - Apple-Native Status Item Rendering

    private func updateStatusBarButton() {
        guard let button = statusItem?.button else { return }

        let active = store.primaryActiveAccount
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        let gEffective = gSnap.effectivePercent ?? store.avgGeminiPercentage
        let cEffective = cSnap.effectivePercent ?? store.avgClaudePercentage

        if let switching = store.switchingHost {
            button.image = symbolTemplateImage("bolt.fill", pointSize: 13)
            button.attributedTitle = makeMenuBarAttributedTitle(" \(switching.displayName)")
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
        } else if !store.accounts.isEmpty {
            let bottleneckPct = min(gEffective, cEffective)
            button.image = makeCompositeStatusImage(
                geminiRatio: gEffective / 100.0,
                claudeRatio: cEffective / 100.0
            )
            if bottleneckPct < 20 {
                let tag = gEffective <= cEffective ? "G" : "C"
                button.attributedTitle = makeMenuBarAttributedTitle(" \(tag) \(AppFormatters.quotaPercent(bottleneckPct))")
            } else {
                button.attributedTitle = makeMenuBarAttributedTitle(" \(AppFormatters.quotaPercent(bottleneckPct))")
            }
        } else {
            button.image = loadMenuBarTemplateImage(size: 16)
            button.attributedTitle = makeMenuBarAttributedTitle("")
        }

        let email = store.displayEmail(active?.email) ?? "尚未绑定账号"
        let g5 = formatPct(gSnap.fiveHourPercent)
        let g7 = formatPct(gSnap.weeklyPercent)
        let c5 = formatPct(cSnap.fiveHourPercent)
        let c7 = formatPct(cSnap.weeklyPercent)
        let hostLine = store.isSplitHostBound
            ? "宿主：\(store.runningHostsCount) 运行中（分绑模式）"
            : "宿主：\(store.runningHostsCount) 运行中"
        button.toolTip = "Antigravity Manager · \(email)\n\(hostLine)\nGemini：5h \(g5) · 7d \(g7)\nClaude：5h \(c5) · 7d \(c7)\n左键打开控制中心 · 右键快速切号"
    }

    private func makeMenuBarAttributedTitle(_ text: String) -> NSAttributedString {
        guard !text.isEmpty else { return NSAttributedString(string: "") }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .baselineOffset: 0.4
        ]
        return NSAttributedString(string: text, attributes: attrs)
    }

    /// Renders a crisp Retina monochrome template image: [Antigravity A] + dual micro-bars (top: Gemini, bottom: Claude).
    /// Automatically adapts to macOS 26 Light/Dark & transparent menu bar vibrancy.
    private func makeCompositeStatusImage(geminiRatio: Double, claudeRatio: Double) -> NSImage {
        let iconSize: CGFloat = 15
        let gap: CGFloat = 3.5
        let gaugeWidth: CGFloat = 14
        let totalWidth = iconSize + gap + gaugeWidth
        let totalHeight: CGFloat = 18

        let gClamped = min(max(geminiRatio, 0), 1)
        let cClamped = min(max(claudeRatio, 0), 1)
        let baseIcon = loadMenuBarTemplateImage(size: iconSize)

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: false) { _ in
            if let baseIcon {
                let iconY = (totalHeight - iconSize) / 2.0
                baseIcon.draw(
                    in: NSRect(x: 0, y: iconY, width: iconSize, height: iconSize),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
            }

            let gaugeX = iconSize + gap
            let barHeight: CGFloat = 3.2
            let barSpacing: CGFloat = 2.6
            let topBarY = (totalHeight / 2.0) + (barSpacing / 2.0)
            let bottomBarY = (totalHeight / 2.0) - (barSpacing / 2.0) - barHeight

            func drawBar(y: CGFloat, ratio: Double) {
                let trackRect = NSRect(x: gaugeX, y: y, width: gaugeWidth, height: barHeight)
                let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
                NSColor.black.withAlphaComponent(0.26).setFill()
                trackPath.fill()

                if ratio > 0.01 {
                    let fillW = max(barHeight, gaugeWidth * CGFloat(ratio))
                    let fillRect = NSRect(x: gaugeX, y: y, width: min(gaugeWidth, fillW), height: barHeight)
                    let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
                    NSColor.black.setFill()
                    fillPath.fill()
                }
            }

            // Top bar = Gemini, Bottom bar = Claude
            drawBar(y: topBarY, ratio: gClamped)
            drawBar(y: bottomBarY, ratio: cClamped)
            return true
        }
        image.isTemplate = true
        return image
    }

    private func symbolTemplateImage(_ symbolName: String, pointSize: CGFloat) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Antigravity Manager")?
            .withSymbolConfiguration(cfg)
        img?.isTemplate = true
        return img
    }

    private func loadMenuBarTemplateImage(size: CGFloat) -> NSImage? {
        if let img = NSImage(named: "MenuBarIconTemplate") {
            let copy = (img.copy() as? NSImage) ?? img
            copy.size = NSSize(width: size, height: size)
            copy.isTemplate = true
            return copy
        }
        return symbolTemplateImage("a.circle.fill", pointSize: size - 2)
    }

    private func formatPct(_ value: Double?) -> String {
        AppFormatters.quotaPercent(value)
    }

    // MARK: - Click Handling

    @objc private func handleStatusBarClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePanel()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            panel?.close()
            showQuickContextMenu()
        } else {
            togglePanel()
        }
    }

    private func togglePanel() {
        guard let panel, let button = statusItem?.button else { return }
        if panel.isShown {
            panel.close()
        } else {
            panel.show(below: button)
        }
    }

    // MARK: - Native macOS Right-Click Context Menu (Section Headers, Subtitles, Per-Host Submenus)

    private func showQuickContextMenu() {
        guard let button = statusItem?.button, let item = statusItem else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false

        let active = store.primaryActiveAccount
        let headerTitle = store.isSplitHostBound
            ? "多宿主分绑中 · \(store.runningHostsCount) 运行"
            : "当前活跃 · \(store.displayEmail(active?.email) ?? "未绑定账号")"
        menu.addItem(.sectionHeader(title: headerTitle))

        let smartItem = NSMenuItem(title: "一键智能热切全部宿主", action: #selector(contextSmartSwitch), keyEquivalent: "")
        smartItem.target = self
        smartItem.image = symbolTemplateImage("bolt.fill", pointSize: 13)
        smartItem.isEnabled = store.recommendation != nil && store.switchingHost == nil
        if let rec = store.recommendation {
            smartItem.subtitle = "推荐 \(store.displayTitle(for: rec.account)) · \(rec.reason)"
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
            if let icon = AppIconResolver.icon(for: host) {
                let smallIcon = (icon.copy() as? NSImage) ?? icon
                smallIcon.size = NSSize(width: 16, height: 16)
                hostItem.image = smallIcon
            }
            let stateLabel = running ? "运行中" : (installed ? "已安装" : "未检测到")
            hostItem.subtitle = store.displayEmail(status?.activeEmail).map { "\($0) · \(stateLabel)" } ?? stateLabel
            hostItem.isEnabled = installed && !healthy.isEmpty

            if installed && !healthy.isEmpty {
                let sub = NSMenu()
                let currentEmail = status?.activeEmail?.lowercased()
                for acc in healthy.prefix(12) {
                    let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                    let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                    let accItem = NSMenuItem(title: store.displayEmail(acc.email), action: #selector(contextSwitchSingleHost(_:)), keyEquivalent: "")
                    accItem.target = self
                    accItem.representedObject = HostSwitchPayload(accountId: acc.id, host: host)
                    accItem.subtitle = "\(acc.tier.rawValue) · G \(formatPct(gs.fiveHourPercent))/\(formatPct(gs.weeklyPercent)) · C \(formatPct(cs.fiveHourPercent))/\(formatPct(cs.weeklyPercent))"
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
                let accItem = NSMenuItem(title: store.displayEmail(acc.email), action: #selector(contextSwitchAccount(_:)), keyEquivalent: "")
                accItem.target = self
                accItem.representedObject = acc.id
                accItem.subtitle = "\(acc.tier.rawValue) · G \(formatPct(gs.fiveHourPercent))/\(formatPct(gs.weeklyPercent)) · C \(formatPct(cs.fiveHourPercent))/\(formatPct(cs.weeklyPercent))"
                accItem.state = (!store.isSplitHostBound && acc.id == active?.id) ? .on : .off
                accItem.isEnabled = store.switchingHost == nil
                menu.addItem(accItem)
            }
        }

        menu.addItem(.separator())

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
