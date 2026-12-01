import AntigravityCore
import UIKit

#if targetEnvironment(macCatalyst)
import AppKit
#endif

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var observerId: UUID?
    private weak var rootSplitVC: RootSplitViewController?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene,
              let appDelegate = UIApplication.shared.delegate as? AppDelegate else {
            return
        }

        let coordinator = appDelegate.coordinator!
        let rootVC = RootSplitViewController(coordinator: coordinator)
        self.rootSplitVC = rootVC

        #if targetEnvironment(macCatalyst)
        windowScene.sizeRestrictions?.minimumSize = CGSize(width: 960, height: 640)
        windowScene.title = "Antigravity Manager"

        let toolbar = NSToolbar(identifier: "com.antigravity.swift.mainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false

        if let titlebar = windowScene.titlebar {
            titlebar.toolbar = toolbar
            titlebar.toolbarStyle = .unified
            titlebar.titleVisibility = .visible
            titlebar.separatorStyle = .automatic
        }
        #endif

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = rootVC
        window.makeKeyAndVisible()
        self.window = window

        applyTheme(coordinator.config.theme)
        observerId = coordinator.addObserver { [weak self] snapshot in
            self?.applyTheme(snapshot.config.theme)
        }

        appDelegate.bridgeAdapter.onActivateMainWindow = { [weak self] in
            self?.window?.makeKeyAndVisible()
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
            if let id = observerId {
                appDelegate.coordinator.removeObserver(id)
            }
            appDelegate.bridgeAdapter.onActivateMainWindow = nil
        }
    }

    private func applyTheme(_ mode: AppThemeMode) {
        guard let window else { return }
        switch mode {
        case .system: window.overrideUserInterfaceStyle = .unspecified
        case .light: window.overrideUserInterfaceStyle = .light
        case .dark: window.overrideUserInterfaceStyle = .dark
        }
    }
}

#if targetEnvironment(macCatalyst)
private extension NSToolbarItem.Identifier {
    static let smartSwitch = NSToolbarItem.Identifier("com.antigravity.toolbar.smartSwitch")
    static let refreshAll = NSToolbarItem.Identifier("com.antigravity.toolbar.refreshAll")
    static let addAccount = NSToolbarItem.Identifier("com.antigravity.toolbar.addAccount")
}

extension SceneDelegate: NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .toggleSidebar,
            .flexibleSpace,
            .smartSwitch,
            .refreshAll,
            .addAccount
        ]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case .smartSwitch:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "智能切号"
            item.toolTip = "一键智能热切至全部宿主 (⇧⌘S)"
            item.image = UIImage(systemName: "bolt.fill")
            item.target = self
            item.action = #selector(handleToolbarSmartSwitch)
            return item

        case .refreshAll:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "刷新配额"
            item.toolTip = "刷新全部账号配额与宿主状态 (⌘R)"
            item.image = UIImage(systemName: "arrow.clockwise")
            item.target = self
            item.action = #selector(handleToolbarRefresh)
            return item

        case .addAccount:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "添加账号"
            item.toolTip = "添加 Google 账号 (⌘N)"
            item.image = UIImage(systemName: "plus")
            item.target = self
            item.action = #selector(handleToolbarAddAccount)
            return item

        default:
            return nil
        }
    }

    @objc private func handleToolbarSmartSwitch() {
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }
        Task { @MainActor in
            do {
                _ = try await appDelegate.coordinator.smartSwitch(target: .all)
            } catch {
                NotificationCenter.default.post(name: .antigravityShowToast, object: error.localizedDescription)
            }
        }
    }

    @objc private func handleToolbarRefresh() {
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }
        Task { @MainActor in
            await appDelegate.coordinator.refreshAllQuotas()
        }
    }

    @objc private func handleToolbarAddAccount() {
        NotificationCenter.default.post(name: .antigravityRequestAddAccount, object: nil)
    }
}
#endif
