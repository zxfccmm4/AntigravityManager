import AntigravityCore
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    private(set) var bridgeAdapter: CatalystBridgeAdapter!
    private(set) var coordinator: ManagerCoordinator!

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let bridge = CatalystBridgeAdapter()
        self.bridgeAdapter = bridge

        let storage: StorageManager
        do {
            storage = try StorageManager()
        } catch {
            // Fallback to temporary directory if home dir is unavailable in restricted environments
            let fallback = FileManager.default.temporaryDirectory.appendingPathComponent("antigravity_manager_swift", isDirectory: true)
            storage = try! StorageManager(baseURL: fallback)
        }

        let coordinator = ManagerCoordinator(storage: storage, systemBridge: bridge)
        self.coordinator = coordinator
        bridge.coordinator = coordinator

        bridge.startMenuBar(enabled: coordinator.config.menuBarEnabled)
        coordinator.addObserver { [weak bridge] snapshot in
            bridge?.setMenuBarEnabled(snapshot.config.menuBarEnabled)
            bridge?.pushSnapshot(snapshot)
        }
        coordinator.startBackgroundServices()

        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main else { return }

        let refreshCmd = UIKeyCommand(
            title: "刷新全部配额",
            action: #selector(handleMenuRefresh),
            input: "r",
            modifierFlags: .command
        )
        let addAccountCmd = UIKeyCommand(
            title: "添加账号...",
            action: #selector(handleMenuAddAccount),
            input: "n",
            modifierFlags: .command
        )
        let smartSwitchCmd = UIKeyCommand(
            title: "一键智能切号",
            action: #selector(handleMenuSmartSwitch),
            input: "s",
            modifierFlags: [.command, .shift]
        )

        let actionsMenu = UIMenu(
            title: "Antigravity",
            identifier: UIMenu.Identifier("com.antigravity.swift.menu.actions"),
            options: [],
            children: [addAccountCmd, refreshCmd, smartSwitchCmd]
        )
        builder.insertSibling(actionsMenu, afterMenu: .file)
    }

    @objc private func handleMenuRefresh() {
        Task { @MainActor in
            await coordinator.refreshAllQuotas()
        }
    }

    @objc private func handleMenuAddAccount() {
        NotificationCenter.default.post(name: .antigravityRequestAddAccount, object: nil)
    }

    @objc private func handleMenuSmartSwitch() {
        Task { @MainActor in
            _ = try? await coordinator.smartSwitch(target: .all)
        }
    }
}

extension Notification.Name {
    static let antigravityRequestAddAccount = Notification.Name("antigravityRequestAddAccount")
    static let antigravityShowToast = Notification.Name("antigravityShowToast")
}
