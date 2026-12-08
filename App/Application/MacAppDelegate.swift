import AppKit

@MainActor
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    private(set) var menuBarController: MenuBarController?
    private(set) var notchAlertController: NotchAlertController?
    private weak var store: AppStore?
    private var openMainWindowAction: (() -> Void)?

    func configure(store: AppStore, openMainWindow: @escaping () -> Void) {
        self.store = store
        self.openMainWindowAction = openMainWindow

        if menuBarController == nil {
            menuBarController = MenuBarController(store: store) { [weak self] in
                self?.activateAndOpenMainWindow()
            }
        }
        if notchAlertController == nil {
            notchAlertController = NotchAlertController(store: store) { [weak self] in
                self?.activateAndOpenMainWindow()
            }
        }
    }

    func activateAndOpenMainWindow() {
        NSApplication.shared.unhide(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        if let mainWindow = NSApplication.shared.windows.first(where: { $0.canBecomeMain && !$0.title.isEmpty }) {
            mainWindow.makeKeyAndOrderFront(nil)
        } else {
            openMainWindowAction?()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(store?.config.menuBarEnabled ?? true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            activateAndOpenMainWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.stopBackgroundServices()
    }
}
