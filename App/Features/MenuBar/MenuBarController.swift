import AntigravityCore
import AppKit
import Observation
import SwiftUI

/// 极薄原生 macOS 菜单栏外壳：保留左键打开共享 SwiftUI Liquid Glass 浮窗、
/// 右键弹出极速切号 `NSMenu`、状态栏实时显示模板图标与配额均值百分比。
@MainActor
final class MenuBarController: NSObject {
    private let store: AppStore
    private let onOpenMainWindow: () -> Void
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var isObserving = true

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
            _ = store.isRefreshingAll
            _ = store.accounts
            _ = store.hostStatuses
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
    }

    private func setMenuBarEnabled(_ enabled: Bool) {
        if enabled {
            installStatusItemIfNeeded()
        } else {
            popover?.performClose(nil)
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
            button.image = loadMenuBarTemplateImage()
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        let popoverView = MenuBarPopoverView(
            onOpenMain: { [weak self] in
                self?.popover?.performClose(nil)
                self?.onOpenMainWindow()
            },
            onQuit: { [weak self] in
                self?.store.stopBackgroundServices()
                NSApplication.shared.terminate(nil)
            }
        )
        .environment(store)

        let hostingController = NSHostingController(rootView: popoverView)
        hostingController.sizingOptions = .preferredContentSize

        let pop = NSPopover()
        pop.contentSize = NSSize(width: 400, height: 576)
        pop.behavior = .transient
        pop.animates = true
        pop.contentViewController = hostingController
        popover = pop
    }

    private func updateStatusBarButton() {
        guard let button = statusItem?.button else { return }
        let active = store.primaryActiveAccount
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        let gPct = Int((gSnap.effectivePercent ?? store.avgGeminiPercentage).rounded())
        let cPct = Int((cSnap.effectivePercent ?? store.avgClaudePercentage).rounded())

        if store.isRefreshingAll {
            button.title = " ↻"
        } else if !store.accounts.isEmpty {
            button.title = " \((gPct + cPct) / 2)%"
        } else {
            button.title = ""
        }

        let email = active?.email ?? "尚未绑定账号"
        let g5 = formatPct(gSnap.fiveHourPercent)
        let g7 = formatPct(gSnap.weeklyPercent)
        let c5 = formatPct(cSnap.fiveHourPercent)
        let c7 = formatPct(cSnap.weeklyPercent)
        button.toolTip = "Antigravity · \(email)\nGemini: 5h \(g5) / 7d \(g7)\nClaude: 5h \(c5) / 7d \(c7)\n左键打开控制中心 · 右键极速切号"
    }

    private func formatPct(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int(value.rounded()))%"
    }

    private func loadMenuBarTemplateImage() -> NSImage? {
        if let img = NSImage(named: "MenuBarIconTemplate") {
            let copy = (img.copy() as? NSImage) ?? img
            copy.size = NSSize(width: 17, height: 17)
            copy.isTemplate = true
            return copy
        }
        let fallback = NSImage(systemSymbolName: "a.circle.fill", accessibilityDescription: "Antigravity Manager")
        fallback?.isTemplate = true
        return fallback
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

    private func togglePopover(_ sender: AnyObject?) {
        guard let pop = popover, let button = statusItem?.button else { return }
        if pop.isShown {
            pop.performClose(sender)
        } else {
            pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    private func showQuickContextMenu() {
        guard let button = statusItem?.button, let item = statusItem else { return }
        let menu = NSMenu()

        let active = store.primaryActiveAccount
        let headerItem = NSMenuItem(title: "当前：\(active?.email ?? "尚未绑定账号")", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let smartItem = NSMenuItem(title: "⚡ 一键智能热切全部宿主", action: #selector(contextSmartSwitch), keyEquivalent: "")
        smartItem.target = self
        smartItem.isEnabled = store.recommendation != nil
        menu.addItem(smartItem)

        menu.addItem(.separator())

        let healthy = store.healthyAccountsSorted
        if healthy.isEmpty {
            let emptyItem = NSMenuItem(title: "暂无可用账号", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for acc in healthy.prefix(12) {
                let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                let title = "\(acc.email)  [\(acc.tier.rawValue)]  G \(formatPct(gs.fiveHourPercent))/\(formatPct(gs.weeklyPercent)) · C \(formatPct(cs.fiveHourPercent))/\(formatPct(cs.weeklyPercent))"
                let accItem = NSMenuItem(title: title, action: #selector(contextSwitchAccount(_:)), keyEquivalent: "")
                accItem.target = self
                accItem.representedObject = acc.id
                accItem.state = (acc.id == active?.id) ? .on : .off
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
        Task { await store.smartSwitch(target: .all) }
    }

    @objc private func contextSwitchAccount(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, !id.isEmpty else { return }
        Task { await store.switchAccount(id: id, target: .all) }
    }

    @objc private func contextRefresh() {
        Task { await store.refreshAllQuotas() }
    }

    @objc private func contextOpenMain() {
        onOpenMainWindow()
    }

    @objc private func contextQuit() {
        store.stopBackgroundServices()
        NSApplication.shared.terminate(nil)
    }
}
