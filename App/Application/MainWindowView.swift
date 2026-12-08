import AntigravityCore
import SwiftUI

struct MainWindowView: View {
    @Environment(AppStore.self) private var store

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var sidebarAutoCollapsedForInspector = false
    @State private var isDispatchPopoverPresented = false

    var body: some View {
        @Bindable var bindableStore = store

        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 188, ideal: 204, max: 232)
        } detail: {
            VStack(spacing: 0) {
                if let alert = store.activeLowQuotaAlert {
                    MainWindowLowQuotaBanner(alert: alert)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    HairlineDivider()
                }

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
            .animation(.spring(duration: 0.26, bounce: 0.12), value: store.activeLowQuotaAlert?.id)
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
                ToolbarLiveStatusButton(isPresented: $isDispatchPopoverPresented)
                    .popover(isPresented: $isDispatchPopoverPresented, arrowEdge: .bottom) {
                        GlobalHostDispatchPopover {
                            isDispatchPopoverPresented = false
                        }
                        .environment(store)
                    }
            }

            ToolbarSpacer(.flexible)

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.toggleAccountMasking()
                } label: {
                    Label(
                        store.isAccountMasked ? "显示账号信息" : "隐藏账号信息",
                        systemImage: store.isAccountMasked ? "eye.slash.fill" : "eye"
                    )
                    .foregroundStyle(store.isAccountMasked ? Color.accentColor : Color.primary)
                    .contentTransition(.symbolEffect(.replace))
                }
                .help(store.isAccountMasked ? "当前已开启账号隐私打码，点击显示完整账号 (⇧⌘P)" : "开启账号隐私打码，隐藏邮箱与昵称 (⇧⌘P)")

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

// MARK: - Native macOS 26 Toolbar Live Status Pill (Renders inside Authentic System Liquid Glass Toolbar)

private struct ToolbarLiveStatusButton: View {
    @Environment(AppStore.self) private var store
    @Binding var isPresented: Bool

    var body: some View {
        let isRunning = store.runningHostsCount > 0
        let active = store.primaryActiveAccount
        let window = store.config.quotaDisplayWindow
        let gPct = active?.quota?.geminiPercentage(for: window)
        let cPct = active?.quota?.claudePercentage(for: window)

        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                StatusDot(
                    color: store.switchingHost != nil
                        ? AppleTokens.warning
                        : (isRunning ? AppleTokens.healthy : Color.secondary.opacity(0.4)),
                    size: 6.5
                )

                if let switching = store.switchingHost {
                    Text("正在热切 \(switching.displayName)…")
                        .font(.callout.weight(.medium))
                } else if store.isSplitHostBound {
                    Text("\(store.distinctBoundAccountIds.count) 账号分绑 · \(store.runningHostsCount) 宿主运行")
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                } else if let active {
                    Text(store.displayEmail(active.email))
                        .font(.callout.weight(.medium))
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
                    .font(.caption.weight(.semibold).monospaced())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text("未绑定活跃账号")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: 290)
        }
        .help("查看本地四宿主绑定实况或快捷调度（当前显示周期：\(window.displayName)）")
    }

    private func fmt(_ val: Double?) -> String {
        val.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}

// MARK: - Native Host Dispatch Popover (Never Blindly Overwrites Split Bindings)

private struct GlobalHostDispatchPopover: View {
    @Environment(AppStore.self) private var store
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本地宿主实时调度")
                    .font(.headline)
                Spacer()
                Text(store.isSplitHostBound ? "分绑模式" : "\(store.runningHostsCount) 运行中")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 5) {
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
                                    .font(.callout.weight(.semibold))
                                StatusDot(color: AppleTokens.hostTint(running: running, installed: installed), size: 5.5)
                            }
                            Text(store.displayEmail(status?.activeEmail) ?? (installed ? "未绑定账号" : "未检测到安装"))
                                .font(.caption)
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
                                    Button(store.displayEmail(acc.email)) {
                                        onDismiss()
                                        Task { await store.switchAccount(id: acc.id, target: host) }
                                    }
                                }
                            }
                            .controlSize(.small)
                            .fixedSize()
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            if let rec = store.recommendation {
                Divider()

                Button {
                    onDismiss()
                    Task { await store.smartSwitch(target: .all) }
                } label: {
                    Label("全部宿主热切至 \(store.displayTitle(for: rec.account))", systemImage: "bolt.fill")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(store.switchingHost != nil)
            }
        }
        .padding(14)
        .frame(width: 316)
    }
}

// MARK: - Main Window Synchronized 5h Low-Quota Alert Banner

private struct MainWindowLowQuotaBanner: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    let alert: LowQuotaAlertPayload

    var body: some View {
        let isAuto = alert.autoSwitchEnabled && alert.recommendedCandidate != nil
        let accent: Color = isAuto ? AppleTokens.critical : AppleTokens.warning
        let remaining = store.lowQuotaCountdownRemaining
        let totalSecs = max(1, alert.autoSwitchDelaySeconds)
        let fraction = remaining.map { Double(max(0, $0)) / Double(totalSecs) } ?? 0

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AppleFeatureBadge(systemImage: "exclamationmark.triangle.fill", tint: accent, size: 30)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("5 小时额度已低于 \(alert.thresholdPercent)%")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.primary)

                        SemanticMicroPill(text: alert.breachSummaryText, color: accent)

                        if alert.isPreview {
                            SemanticMicroPill(text: "模拟预览", color: .purple)
                        }

                        if isAuto, let sec = remaining {
                            Text("\(sec) 秒后自动切换")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .contentTransition(.numericText())
                                .foregroundStyle(accent)
                        }
                    }

                    if let candidate = alert.recommendedCandidate {
                        Text("当前账号 \(store.displayEmail(alert.account.email)) 已触及阈值，是否将\(alert.scopeLabel)热切至 \(store.displayEmail(candidate.account.email))（\(candidate.reason)）？")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("当前账号 \(store.displayEmail(alert.account.email)) 已触及阈值，暂无高于 \(alert.thresholdPercent)% 的备用健康账号。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    if alert.recommendedCandidate != nil {
                        Button(isAuto ? "取消自动切换" : "暂不切换") {
                            store.dismissLowQuotaAlert(userCancelled: true)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            Task { await store.confirmLowQuotaSwitch(isAutoTriggered: false) }
                        } label: {
                            Label("立即切换", systemImage: "bolt.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(store.switchingHost != nil)
                    } else {
                        Button("添加账号") {
                            store.dismissLowQuotaAlert(userCancelled: false)
                            store.isAddAccountSheetPresented = true
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button("忽略") {
                            store.dismissLowQuotaAlert(userCancelled: true)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(accent.opacity(colorScheme == .dark ? 0.14 : 0.08))

            if isAuto, remaining != nil {
                PrecisionProgressBar(
                    progress: fraction,
                    tint: accent,
                    height: 2.5,
                    animateOnAppear: false
                )
            }
        }
    }
}

// MARK: - Native macOS Window Footer Status Bar

private struct MainStatusFooterBar: View {
    @Environment(AppStore.self) private var store

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.0.0"
    }

    var body: some View {
        VStack(spacing: 0) {
            HairlineDivider()

            HStack(spacing: 10) {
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
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .frame(height: 26)
            .background(AppleTokens.canvasBackground)
        }
    }
}
