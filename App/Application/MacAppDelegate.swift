import AntigravityCore
import AppKit
import Observation

@MainActor
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    let store = AppStore.makeLive()
    private(set) var mainWindowController: MainWindowController?
    private(set) var menuBarController: MenuBarController?
    private(set) var notchAlertController: NotchAlertController?
    private var isObservingTheme = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()

        let mainWC = MainWindowController(store: store)
        mainWindowController = mainWC

        menuBarController = MenuBarController(store: store) { [weak self] in
            self?.activateAndOpenMainWindow()
        }

        notchAlertController = NotchAlertController(store: store) { [weak self] in
            self?.activateAndOpenMainWindow()
        }

        observeTheme()
        mainWC.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)

        Task {
            await store.bootstrapIfNeeded()
        }
    }

    private func observeTheme() {
        NSApplication.shared.appearance = store.preferredAppearance
        withObservationTracking {
            _ = store.config.theme
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObservingTheme else { return }
                self.observeTheme()
            }
        }
    }

    func activateAndOpenMainWindow() {
        NSApplication.shared.unhide(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        if mainWindowController == nil {
            mainWindowController = MainWindowController(store: store)
        }
        mainWindowController?.showWindow(nil)
        mainWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !store.config.menuBarEnabled
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            activateAndOpenMainWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        isObservingTheme = false
        store.stopBackgroundServices()
    }

    // MARK: - Native macOS Main Menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Antigravity Manager")
        let aboutItem = NSMenuItem(title: "关于 Antigravity Manager", action: #selector(openAbout), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        appMenu.addItem(NSMenuItem(title: "隐藏 Antigravity Manager", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(NSMenuItem(title: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "退出 Antigravity Manager", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File Menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let addAccItem = NSMenuItem(title: "添加 Google 账号…", action: #selector(openAddAccount), keyEquivalent: "n")
        addAccItem.target = self
        fileMenu.addItem(addAccItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit Menu (for copy/paste in text fields)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Antigravity Menu
        let agyMenuItem = NSMenuItem()
        let agyMenu = NSMenu(title: "Antigravity")

        let smartItem = NSMenuItem(title: "一键智能热切全部宿主", action: #selector(triggerSmartSwitch), keyEquivalent: "s")
        smartItem.keyEquivalentModifierMask = [.command, .shift]
        smartItem.target = self
        agyMenu.addItem(smartItem)

        let refreshItem = NSMenuItem(title: "刷新全部配额", action: #selector(triggerRefreshAll), keyEquivalent: "r")
        refreshItem.target = self
        agyMenu.addItem(refreshItem)

        let maskItem = NSMenuItem(title: "切换账号隐私打码", action: #selector(triggerPrivacyMask), keyEquivalent: "p")
        maskItem.keyEquivalentModifierMask = [.command, .shift]
        maskItem.target = self
        agyMenu.addItem(maskItem)

        agyMenu.addItem(.separator())
        for section in NavigationSection.allCases {
            let item = NSMenuItem(title: section.title, action: #selector(selectNavigationSection(_:)), keyEquivalent: section.shortcutKey)
            item.target = self
            item.representedObject = section.rawValue
            agyMenu.addItem(item)
        }
        agyMenuItem.submenu = agyMenu
        mainMenu.addItem(agyMenuItem)

        // Window Menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(NSMenuItem(title: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApplication.shared.mainMenu = mainMenu
        NSApplication.shared.windowsMenu = windowMenu
    }

    @objc private func openAbout() {
        activateAndOpenMainWindow()
        store.selectedSection = .settings
        store.selectedSettingsTab = .about
    }

    @objc private func openSettings() {
        activateAndOpenMainWindow()
        store.selectedSection = .settings
        store.selectedSettingsTab = .general
    }

    @objc private func openAddAccount() {
        activateAndOpenMainWindow()
        store.isAddAccountSheetPresented = true
    }

    @objc private func triggerSmartSwitch() {
        Task { await store.smartSwitch(target: .all) }
    }

    @objc private func triggerRefreshAll() {
        Task { await store.refreshAllQuotas() }
    }

    @objc private func triggerPrivacyMask() {
        store.toggleAccountMasking()
    }

    @objc private func selectNavigationSection(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let section = NavigationSection(rawValue: raw) else { return }
        activateAndOpenMainWindow()
        store.selectedSection = section
    }
}
