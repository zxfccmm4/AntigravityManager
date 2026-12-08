import AntigravityCore
import SwiftUI

@main
struct AntigravityManagerApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    @State private var store = AppStore.makeLive()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Antigravity Manager", id: "main") {
            MainWindowView()
                .environment(store)
                .preferredColorScheme(store.preferredColorScheme)
                .frame(minWidth: 960, minHeight: 640)
                .task {
                    appDelegate.configure(store: store) {
                        openWindow(id: "main")
                    }
                    await store.bootstrapIfNeeded()
                }
        }
        .defaultSize(width: 1140, height: 760)
        .windowToolbarStyle(.unified)
        .commands {
            AntigravityCommands(store: store) {
                appDelegate.activateAndOpenMainWindow()
            }
        }

        Settings {
            SettingsView(isStandaloneWindow: true)
                .environment(store)
                .preferredColorScheme(store.preferredColorScheme)
                .frame(minWidth: 680, idealWidth: 740, minHeight: 600, idealHeight: 660)
                .task {
                    await store.bootstrapIfNeeded()
                }
        }
    }
}

private struct AntigravityCommands: Commands {
    let store: AppStore
    let onOpenMainWindow: () -> Void

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于 Antigravity Manager") {
                onOpenMainWindow()
                store.selectedSection = .settings
                store.selectedSettingsTab = .about
            }
        }

        CommandGroup(after: .newItem) {
            Button("添加 Google 账号...") {
                store.isAddAccountSheetPresented = true
            }
            .keyboardShortcut("n", modifiers: .command)
        }

        CommandMenu("Antigravity") {
            Button("一键智能热切全部宿主") {
                Task { await store.smartSwitch(target: .all) }
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(store.recommendation == nil || store.switchingHost != nil)

            Button("刷新全部配额") {
                Task { await store.refreshAllQuotas() }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(store.isRefreshingAll)

            Button(store.isAccountMasked ? "关闭账号隐私打码" : "开启账号隐私打码") {
                store.toggleAccountMasking()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])

            Divider()

            ForEach(NavigationSection.allCases) { section in
                Button(section.title) {
                    store.selectedSection = section
                }
                .keyboardShortcut(section.shortcutKey, modifiers: .command)
            }
        }
    }
}
