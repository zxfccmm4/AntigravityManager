import AntigravityCore
import SwiftUI

struct MainWindowView: View {
    @Environment(AppStore.self) private var store
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        @Bindable var bindableStore = store

        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 222, ideal: 244, max: 276)
        } detail: {
            ZStack {
                AmbientLiquidBackdrop()

                detailContent
                    .id(store.selectedSection)
                    .transition(.blurReplace)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.spring(duration: 0.36, bounce: 0.12), value: store.selectedSection)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            ToolbarSpacer(.flexible)

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await store.smartSwitch(target: .all) }
                } label: {
                    Label("智能切号", systemImage: "bolt.fill")
                }
                .disabled(store.recommendation == nil || store.switchingHost != nil)
                .help("一键智能热切至全部宿主 (⇧⌘S)")

                Button {
                    Task { await store.refreshAllQuotas() }
                } label: {
                    Label("刷新配额", systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, isActive: store.isRefreshingAll)
                }
                .disabled(store.isRefreshingAll)
                .help("刷新全部账号配额与宿主状态 (⌘R)")

                Button {
                    store.isAddAccountSheetPresented = true
                } label: {
                    Label("添加账号", systemImage: "plus")
                }
                .help("添加 Google 账号 (⌘N)")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if store.selectedSection != .settings {
                LiquidGlassQuickDock(
                    canSmartSwitch: store.recommendation != nil,
                    isRefreshing: store.isRefreshingAll,
                    isSwitching: store.switchingHost != nil,
                    onSmartSwitch: { Task { await store.smartSwitch(target: .all) } },
                    onRefresh: { Task { await store.refreshAllQuotas() } },
                    onAddAccount: { store.isAddAccountSheetPresented = true }
                )
                .padding(.trailing, 20)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.currentToast {
                LiquidGlassToastHUD(toast: toast)
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
            }
        }
        .sheet(isPresented: $bindableStore.isAddAccountSheetPresented) {
            AddAccountSheet()
                .environment(store)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch store.selectedSection {
        case .dashboard:
            DashboardView()
        case .accounts:
            AccountsView()
        case .telemetry:
            TelemetryView()
        case .settings:
            SettingsView(isStandaloneWindow: false)
        }
    }
}
