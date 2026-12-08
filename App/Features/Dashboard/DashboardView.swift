import AntigravityCore
import SwiftUI

struct DashboardView: View {
    @Environment(AppStore.self) private var store

    /// When hosts are split-bound across multiple accounts, clicking a host tile focuses that host's bound account.
    @State private var focusedHost: TargetHost?

    private var spotlightAccount: Account? {
        if let focusedHost, let acc = store.account(forHost: focusedHost) {
            return acc
        }
        return store.primaryActiveAccount
    }

    var body: some View {
        ScrollView {
            if store.accounts.isEmpty {
                onboardingEmptyState
                    .padding(.horizontal, 24)
                    .padding(.top, 72)
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    framelessKPIStrip
                        .staggeredEntrance(index: 0)

                    asymmetricFocalStage
                        .staggeredEntrance(index: 1)

                    VStack(alignment: .leading, spacing: 10) {
                        SectionBarHeader(
                            title: "本地四宿主",
                            detail: "点击槽位查看配额，点击切号对单宿主无感热切"
                        )
                        hostTileGrid
                    }
                    .staggeredEntrance(index: 2)
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 28)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .navigationTitle("概览")
    }

    // MARK: - 1. Frameless 4-Column Hairline KPI Strip

    private var framelessKPIStrip: some View {
        let healthy = store.healthyAccountCount
        let total = store.accounts.count
        let healthyRatio = total > 0 ? Double(healthy) / Double(total) : 0
        let geminiPct = Int(store.avgGeminiPercentage.rounded())
        let claudePct = Int(store.avgClaudePercentage.rounded())
        let telemetry = store.todayTelemetry

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                kpiColumn(label: "可用账号") {
                    HStack(spacing: 10) {
                        AnimatedQuotaRingView(
                            progress: healthyRatio,
                            tint: healthy == total ? AppleTokens.healthy : (healthy == 0 ? AppleTokens.critical : AppleTokens.warning),
                            size: 30,
                            lineWidth: 3.4
                        )
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(healthy)")
                                .font(.system(size: 24, weight: .semibold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(.primary)
                            Text("/ \(total)")
                                .font(.system(size: 16, weight: .regular))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                HairlineDivider(vertical: true)
                    .frame(height: 40)

                kpiColumn(label: "Gemini 均值") {
                    HStack(spacing: 10) {
                        AnimatedQuotaRingView(
                            progress: store.avgGeminiPercentage / 100.0,
                            tint: AppleTokens.poolBarColor(percent: store.avgGeminiPercentage, poolTint: AppleTokens.geminiTint),
                            size: 30,
                            lineWidth: 3.4
                        )
                        Text("\(geminiPct)%")
                            .font(.system(size: 24, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(AppleTokens.quotaTextColor(for: Double(geminiPct)))
                    }
                }

                HairlineDivider(vertical: true)
                    .frame(height: 40)

                kpiColumn(label: "Claude 均值") {
                    HStack(spacing: 10) {
                        AnimatedQuotaRingView(
                            progress: store.avgClaudePercentage / 100.0,
                            tint: AppleTokens.poolBarColor(percent: store.avgClaudePercentage, poolTint: AppleTokens.claudeTint),
                            size: 30,
                            lineWidth: 3.4
                        )
                        Text("\(claudePct)%")
                            .font(.system(size: 24, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(AppleTokens.quotaTextColor(for: Double(claudePct)))
                    }
                }

                HairlineDivider(vertical: true)
                    .frame(height: 40)

                kpiColumn(label: "今日 Token") {
                    HStack(spacing: 10) {
                        Text(AppFormatters.compactCount(telemetry.totalTokens))
                            .font(.system(size: 24, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.primary)

                        MiniTelemetryWaveSparkline(
                            buckets: telemetry.hourlyBuckets,
                            tint: AppleTokens.geminiTint,
                            height: 24
                        )
                        .frame(width: 56)
                    }
                }
            }
            .padding(.vertical, 8)

            HairlineDivider()
                .padding(.top, 8)
        }
    }

    private func kpiColumn<Value: View>(label: String, @ViewBuilder value: () -> Value) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            value()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2. Asymmetric Split Focal Stage

    private var asymmetricFocalStage: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                activeAccountPanel
                    .frame(maxWidth: .infinity)
                smartPickPanel
                    .frame(width: 312)
            }
            .frame(minWidth: 740)

            VStack(spacing: 14) {
                activeAccountPanel
                smartPickPanel
            }
        }
    }

    private var activeAccountPanel: some View {
        let active = spotlightAccount
        let boundHosts = active.map { store.activeHosts(for: $0) } ?? []
        let empty = DualPoolWindowSnapshot()
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? empty

        return PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 11) {
                    AccountMonogramView(
                        email: active?.email ?? "A",
                        restricted: active?.isRestricted ?? false,
                        size: 36,
                        isActive: !boundHosts.isEmpty,
                        masked: store.isAccountMasked
                    )

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 6) {
                            Text(focusedHost.map { "\($0.displayName) 当前账号" } ?? "当前主力账号")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)

                            if store.isSplitHostBound {
                                SemanticMicroPill(text: "多宿主分绑", color: Color.accentColor)
                            }
                        }

                        HStack(spacing: 7) {
                            Text(store.displayEmail(active?.email) ?? "尚未绑定账号")
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            if let acc = active {
                                TierPillBadge(tier: acc.tier)
                            }
                        }
                    }

                    Spacer(minLength: 6)

                    if !boundHosts.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(boundHosts) { h in
                                HostAppIconView(host: h, size: 17, showShadow: false)
                            }
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(AppleTokens.elevatedSurface, in: Capsule())
                    }

                    if let acc = active {
                        Button("详情") {
                            store.navigateToAccountDetail(acc.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("在账号工作台展开检查器")
                    }
                }

                HairlineDivider()

                VStack(spacing: 14) {
                    DualTrackPoolView(
                        pool: .gemini,
                        poolName: "Gemini 配额池",
                        tint: AppleTokens.geminiTint,
                        snapshot: gSnap,
                        compact: false
                    )

                    HairlineDivider()
                        .opacity(0.6)

                    DualTrackPoolView(
                        pool: .claude,
                        poolName: "Claude 配额池",
                        tint: AppleTokens.claudeTint,
                        snapshot: cSnap,
                        compact: false
                    )
                }

                if let acc = active {
                    HStack(spacing: 8) {
                        Text("优先级 P\(acc.priority)")
                            .monospacedDigit()
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text("上次同步 \(AppFormatters.relativeDate(timestamp: acc.quota?.lastUpdated ?? 0))")
                        if let reason = acc.restrictionReason {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text(reason)
                                .foregroundStyle(AppleTokens.critical)
                        }
                        Spacer()
                    }
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
                }
            }
        }
    }

    // MARK: - Smart Pick Dispatch Panel (Native Apple Prominent Button + Native Menus)

    private var smartPickPanel: some View {
        let rec = store.recommendation

        return PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        ) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("智能切号")
                        .font(.headline)
                    Spacer()
                    if let rec {
                        TierPillBadge(tier: rec.account.tier)
                    }
                }

                // Native macOS Compact Bordered Pickers
                HStack(spacing: 8) {
                    Menu {
                        ForEach(SwitchStrategy.allCases) { strategy in
                            Button {
                                store.updateConfig { $0.defaultStrategy = strategy }
                            } label: {
                                if strategy == store.config.defaultStrategy {
                                    Label(strategy.displayName, systemImage: "checkmark")
                                } else {
                                    Text(strategy.displayName)
                                }
                            }
                        }
                    } label: {
                        Text(store.config.defaultStrategy.displayName)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Menu {
                        ForEach(ModelPoolPreference.allCases) { pref in
                            Button {
                                store.updateConfig { $0.defaultPoolPreference = pref }
                            } label: {
                                if pref == store.config.defaultPoolPreference {
                                    Label(pref.displayName, systemImage: "checkmark")
                                } else {
                                    Text(pref.displayName)
                                }
                            }
                        }
                    } label: {
                        Text(store.config.defaultPoolPreference.displayName)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("最佳候选")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)

                    if let rec {
                        Text(store.displayEmail(rec.account.email))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Text(rec.reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("暂无可切换的健康候选账号")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 3)

                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Button {
                            Task { await store.smartSwitch(target: .all) }
                        } label: {
                            HStack(spacing: 6) {
                                if store.switchingHost != nil {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "bolt.fill")
                                }
                                Text(store.switchingHost != nil ? "正在热切…" : "立即切换至最佳账号")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(rec == nil || store.switchingHost != nil)

                        Menu {
                            ForEach(TargetHost.individualHosts) { host in
                                let installed = store.hostStatus(for: host)?.installed == true
                                Button("仅热切 \(host.fullTitle)") {
                                    Task { await store.smartSwitch(target: host) }
                                }
                                .disabled(!installed)
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .fixedSize()
                        .disabled(rec == nil || store.switchingHost != nil)
                        .help("仅对单个宿主执行智能热切")
                    }

                    Button {
                        Task { await store.refreshAllQuotas() }
                    } label: {
                        Label(
                            store.isRefreshingAll ? "正在同步全部配额…" : "刷新全部配额",
                            systemImage: "arrow.clockwise"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(store.isRefreshingAll)
                }
            }
        }
    }

    // MARK: - 3. 4 Compact Flat Host Tiles

    private var hostTileGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 186, maximum: 320), spacing: 12)],
            spacing: 12
        ) {
            ForEach(TargetHost.individualHosts) { host in
                HostStatusTile(
                    host: host,
                    status: store.hostStatus(for: host),
                    isFocused: focusedHost == host,
                    onSelect: {
                        withAnimation(.easeOut(duration: 0.14)) {
                            focusedHost = (focusedHost == host) ? nil : host
                        }
                    }
                )
            }
        }
    }

    // MARK: - Empty Onboarding State

    private var onboardingEmptyState: some View {
        ContentUnavailableView {
            VStack(spacing: 12) {
                BrandMarkIcon(size: 52)
                Text("尚未添加 Antigravity 账号")
            }
        } description: {
            Text("添加 Google 账号即可实时监控 Gemini 与 Claude 的 5h / 7d 配额，并对本地四宿主执行无感热切。")
                .frame(maxWidth: 400)
        } actions: {
            HStack(spacing: 10) {
                Button {
                    store.isAddAccountSheetPresented = true
                } label: {
                    Label("添加 Google 账号", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("前往账号页导入备份") {
                    store.selectedSection = .accounts
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }
}

private struct HostStatusTile: View {
    @Environment(AppStore.self) private var store

    let host: TargetHost
    let status: HostActiveStatus?
    let isFocused: Bool
    let onSelect: () -> Void

    var body: some View {
        let running = status?.running == true
        let installed = status?.installed == true
        let dotColor = AppleTokens.hostTint(running: running, installed: installed)
        let canSwitch = installed && !store.accounts.isEmpty && store.switchingHost == nil

        PrecisionSurface(
            cornerRadius: 10,
            padding: EdgeInsets(top: 12, leading: 13, bottom: 12, trailing: 13),
            interactive: installed,
            isSelected: isFocused
        ) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 9) {
                    HostAppIconView(host: host, size: 24, showShadow: false)
                        .opacity(installed ? 1.0 : 0.35)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 5) {
                            Text(host.displayName)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(installed ? .primary : .secondary)
                            StatusDot(color: dotColor, size: 6)
                        }
                        Text(running ? "运行中" : (installed ? "已安装" : "未检测到安装"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    if installed && !store.accounts.isEmpty {
                        Menu("切号") {
                            if store.recommendation != nil {
                                Button {
                                    Task { await store.smartSwitch(target: host) }
                                } label: {
                                    Label("智能推荐热切", systemImage: "bolt.fill")
                                }
                                Divider()
                            }

                            ForEach(store.healthyAccountsSorted.prefix(10)) { acc in
                                let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                                let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                                let g5 = gs.fiveHourPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                                let c5 = cs.fiveHourPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                                Button("\(store.displayEmail(acc.email))  (G \(g5) · C \(c5))") {
                                    Task { await store.switchAccount(id: acc.id, target: host) }
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .fixedSize()
                        .disabled(!canSwitch)
                    }
                }

                Text(store.displayEmail(status?.activeEmail) ?? (installed ? "未绑定账号" : "可在设置中手动指定路径"))
                    .font(.caption)
                    .foregroundStyle(status?.activeEmail != nil ? .secondary : .tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if installed && status?.activeEmail != nil {
                onSelect()
            }
        }
    }
}
