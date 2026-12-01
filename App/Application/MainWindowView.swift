import AntigravityCore
import SwiftUI

struct MainWindowView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var sidebarAutoCollapsedForInspector = false
    @State private var isDispatchPopoverPresented = false

    var body: some View {
        @Bindable var bindableStore = store

        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 184, ideal: 198, max: 224)
        } detail: {
            VStack(spacing: 0) {
                ZStack {
                    PrecisionCanvasBackdrop()

                    detailContent
                        .id(store.selectedSection)
                        .transition(.opacity)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .animation(.easeOut(duration: 0.14), value: store.selectedSection)

                MainStatusFooterBar()
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: store.selectedSection) { _, newSection in
            if newSection != .accounts && sidebarAutoCollapsedForInspector {
                sidebarAutoCollapsedForInspector = false
                withAnimation(.easeOut(duration: 0.18)) {
                    columnVisibility = .all
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                ToolbarLiveStatusPill(isPresented: $isDispatchPopoverPresented)
                    .popover(isPresented: $isDispatchPopoverPresented, arrowEdge: .bottom) {
                        GlobalHostDispatchPopover {
                            isDispatchPopoverPresented = false
                        }
                        .environment(store)
                    }
            }

            ToolbarItemGroup(placement: .primaryAction) {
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
        .overlay(alignment: .bottom) {
            if let toast = store.currentToast {
                LiquidGlassToastHUD(toast: toast)
                    .padding(.bottom, 38)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.24, bounce: 0.10), value: store.currentToast?.id)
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
            AccountsView(
                onRequestNarrowSidebarCollapse: { shouldCollapse in
                    if shouldCollapse {
                        if columnVisibility != .detailOnly {
                            sidebarAutoCollapsedForInspector = true
                            withAnimation(.easeOut(duration: 0.18)) {
                                columnVisibility = .detailOnly
                            }
                        }
                    } else if sidebarAutoCollapsedForInspector {
                        sidebarAutoCollapsedForInspector = false
                        withAnimation(.easeOut(duration: 0.18)) {
                            columnVisibility = .all
                        }
                    }
                }
            )
        case .telemetry:
            TelemetryView()
        case .settings:
            SettingsView(isStandaloneWindow: false)
        }
    }
}

// MARK: - Proxyman-Style Centered Live Status Pill in Toolbar

private struct ToolbarLiveStatusPill: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isPresented: Bool

    var body: some View {
        let isRunning = store.runningHostsCount > 0
        let active = store.primaryActiveAccount
        let gPct = active?.quota?.effectiveGeminiPercentage
        let cPct = active?.quota?.effectiveClaudePercentage

        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 7) {
                StatusDot(
                    color: store.switchingHost != nil
                        ? AppleTokens.warning
                        : (isRunning ? AppleTokens.healthy : Color.secondary.opacity(0.4)),
                    size: 6.5
                )

                if let switching = store.switchingHost {
                    Text("正在热切 \(switching.displayName)…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                } else if store.isSplitHostBound {
                    Text("\(store.distinctBoundAccountIds.count) 账号分绑 · \(store.runningHostsCount) 宿主运行")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                } else if let active {
                    Text(active.email)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text("·")
                        .foregroundStyle(.tertiary)

                    HStack(spacing: 5) {
                        Text("G \(fmt(gPct))")
                            .foregroundStyle(AppleTokens.geminiTint)
                        Text("C \(fmt(cPct))")
                            .foregroundStyle(AppleTokens.claudeTint)
                    }
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text("未绑定活跃账号")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .frame(maxWidth: 300)
            .background(
                Capsule()
                    .fill(AppleTokens.elevatedSurface(colorScheme).opacity(0.85))
            )
            .overlay(
                Capsule()
                    .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .help("查看四宿主绑定实况或快捷调度")
    }

    private func fmt(_ val: Double?) -> String {
        val.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}

// MARK: - Global Host Dispatch Popover (Never Blindly Overwrites Split Bindings)

private struct GlobalHostDispatchPopover: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本地宿主实时调度")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(store.isSplitHostBound ? "分绑模式" : "\(store.runningHostsCount) 运行中")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 4) {
                ForEach(TargetHost.individualHosts) { host in
                    let status = store.hostStatus(for: host)
                    let installed = status?.installed == true
                    let running = status?.running == true

                    HStack(spacing: 9) {
                        HostAppIconView(host: host, size: 20, showShadow: false)
                            .opacity(installed ? 1.0 : 0.35)

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(host.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                                StatusDot(color: AppleTokens.hostTint(running: running, installed: installed), size: 5.5)
                            }
                            Text(status?.activeEmail ?? (installed ? "未绑定账号" : "未检测到安装"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer(minLength: 6)

                        if installed && !store.accounts.isEmpty {
                            Menu("切号") {
                                if store.recommendation != nil {
                                    Button("智能推荐热切 \(host.displayName)") {
                                        onDismiss()
                                        Task { await store.smartSwitch(target: host) }
                                    }
                                    Divider()
                                }
                                ForEach(store.healthyAccountsSorted.prefix(10)) { acc in
                                    Button(acc.email) {
                                        onDismiss()
                                        Task { await store.switchAccount(id: acc.id, target: host) }
                                    }
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .font(.system(size: 11, weight: .medium))
                            .fixedSize()
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(AppleTokens.elevatedSurface(colorScheme).opacity(0.6))
                    )
                }
            }

            if let rec = store.recommendation {
                HairlineDivider()

                Button {
                    onDismiss()
                    Task { await store.smartSwitch(target: .all) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11))
                        Text("全部宿主热切至 \(rec.account.displayTitle)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(MattePrimaryButtonStyle(compact: true))
                .disabled(store.switchingHost != nil)
            }
        }
        .padding(14)
        .frame(width: 316)
    }
}

// MARK: - Whisper-Quiet 28pt Bottom Status Bar (Replaces Obstructive Floating Dock)

private struct MainStatusFooterBar: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.0.0"
    }

    var body: some View {
        VStack(spacing: 0) {
            HairlineDivider()

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    StatusDot(
                        color: store.healthyAccountCount > 0 ? AppleTokens.healthy : Color.secondary.opacity(0.4),
                        size: 6
                    )
                    Text("\(store.healthyAccountCount)/\(store.accounts.count) 健康")
                        .monospacedDigit()
                }

                Text("·")
                    .foregroundStyle(.quaternary)

                Text("\(store.runningHostsCount)/\(max(store.installedHostsCount, 1)) 宿主运行")
                    .monospacedDigit()

                if let lastSync = store.lastRefreshDate {
                    Text("·")
                        .foregroundStyle(.quaternary)
                    Text("同步 \(AppFormatters.relativeDate(date: lastSync))")
                }

                Spacer()

                if store.todayTelemetry.totalTokens > 0 {
                    Text("今日 \(AppFormatters.compactCount(store.todayTelemetry.totalTokens))")
                        .monospacedDigit()
                    Text("·")
                        .foregroundStyle(.quaternary)
                    Text(String(format: "%.0f tok/s", store.todayTelemetry.avgTps))
                        .monospacedDigit()
                    Text("·")
                        .foregroundStyle(.quaternary)
                }

                Text("v\(appVersion)")
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            .font(.system(size: 11, weight: .regular))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .frame(height: 27)
            .background(AppleTokens.surfaceBackground(colorScheme))
        }
    }
}
