import AntigravityCore
import SwiftUI

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    /// When hosts are split-bound across multiple accounts, clicking a host tile lets the user inspect that host's account in the spotlight.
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
                            detail: "点击槽位查看其配额，点击切号对单宿主无感热切"
                        )
                        hostTileGrid
                    }
                    .staggeredEntrance(index: 2)
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .navigationTitle("概览")
    }

    // MARK: - 1. Frameless 4-Column Hairline KPI Strip (Zero Cards, Pure Typographic Hierarchy)

    private var framelessKPIStrip: some View {
        let healthy = store.healthyAccountCount
        let total = store.accounts.count
        let geminiPct = Int(store.avgGeminiPercentage.rounded())
        let claudePct = Int(store.avgClaudePercentage.rounded())
        let telemetry = store.todayTelemetry

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                kpiColumn(label: "可用账号") {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(healthy)")
                            .font(.system(size: 24, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.primary)
                        Text("/ \(total)")
                            .font(.system(size: 17, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }

                HairlineDivider(vertical: true)
                    .frame(height: 36)

                kpiColumn(label: "Gemini 均值") {
                    Text("\(geminiPct)%")
                        .font(.system(size: 24, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(AppleTokens.quotaTextColor(for: Double(geminiPct)))
                }

                HairlineDivider(vertical: true)
                    .frame(height: 36)

                kpiColumn(label: "Claude 均值") {
                    Text("\(claudePct)%")
                        .font(.system(size: 24, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(AppleTokens.quotaTextColor(for: Double(claudePct)))
                }

                HairlineDivider(vertical: true)
                    .frame(height: 36)

                kpiColumn(label: "今日 Token") {
                    Text(AppFormatters.compactCount(telemetry.totalTokens))
                        .font(.system(size: 24, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.primary)
                }
            }
            .padding(.vertical, 10)

            HairlineDivider()
                .padding(.top, 8)
        }
    }

    private func kpiColumn<Value: View>(label: String, @ViewBuilder value: () -> Value) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            value()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2. Asymmetric Split Focal Stage (Left ~62% Active Account | Right ~38% Smart Pick)

    private var asymmetricFocalStage: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                activeAccountPanel
                    .frame(maxWidth: .infinity)
                smartPickPanel
                    .frame(width: 316)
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
                // Identity Header
                HStack(spacing: 11) {
                    AccountMonogramView(
                        email: active?.email ?? "A",
                        restricted: active?.isRestricted ?? false,
                        size: 36,
                        isActive: !boundHosts.isEmpty
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(focusedHost.map { "\($0.displayName) 当前账号" } ?? "当前主力账号")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)

                            if store.isSplitHostBound {
                                SemanticMicroPill(text: "多宿主分绑", color: AppleTokens.geminiTint)
                            }
                        }

                        HStack(spacing: 7) {
                            Text(active?.email ?? "尚未绑定账号")
                                .font(.system(size: 14, weight: .semibold))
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
                        .background(
                            AppleTokens.elevatedSurface(colorScheme),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                    }

                    if let acc = active {
                        Button {
                            store.navigateToAccountDetail(acc.id)
                        } label: {
                            HStack(spacing: 3) {
                                Text("详情")
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("在账号工作台展开检查器")
                    }
                }

                HairlineDivider()

                // Dual-Track Pools (Clean open rows, zero nested cards)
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

                // Subtle metadata footnote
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
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
                }
            }
        }
    }

    // MARK: - Smart Pick Dispatch Panel (Single Matte-Black Primary CTA)

    private var smartPickPanel: some View {
        let rec = store.recommendation

        return PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        ) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("智能切号")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    if let rec {
                        TierPillBadge(tier: rec.account.tier)
                    }
                }

                // Strategy & Pool Compact Menus
                HStack(spacing: 6) {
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
                        HStack(spacing: 4) {
                            Text(store.config.defaultStrategy.displayName)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(
                            AppleTokens.elevatedSurface(colorScheme),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)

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
                        HStack(spacing: 4) {
                            Text(store.config.defaultPoolPreference.displayName)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(
                            AppleTokens.elevatedSurface(colorScheme),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)
                }

                // Candidate Summary
                VStack(alignment: .leading, spacing: 3) {
                    Text("最佳候选")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)

                    if let rec {
                        Text(rec.account.email)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Text(rec.reason)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("暂无可切换的健康候选账号")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                // Primary Matte-Black CTA + Single-Host Overflow Menu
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
                                        .font(.system(size: 11))
                                }
                                Text(store.switchingHost != nil ? "正在热切…" : "立即切换至最佳账号")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(MattePrimaryButtonStyle())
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
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 30, height: 32)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .background(
                            AppleTokens.elevatedSurface(colorScheme),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
                        )
                        .disabled(rec == nil || store.switchingHost != nil)
                        .help("仅对单个宿主执行智能热切")
                    }

                    Button {
                        Task { await store.refreshAllQuotas() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11))
                                .symbolEffect(.rotate, isActive: store.isRefreshingAll)
                            Text(store.isRefreshingAll ? "正在同步全部配额…" : "刷新全部配额")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(HairlineSecondaryButtonStyle())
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
        VStack(spacing: 14) {
            BrandMarkIcon(size: 48)
            Text("尚未添加 Antigravity 账号")
                .font(.system(size: 17, weight: .semibold))
            Text("添加 Google 账号即可实时监控 Gemini 与 Claude 的 5h / 7d 配额，并对本地四宿主执行无感热切。")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            HStack(spacing: 10) {
                Button {
                    store.isAddAccountSheetPresented = true
                } label: {
                    Label("添加 Google 账号", systemImage: "plus")
                }
                .buttonStyle(MattePrimaryButtonStyle())

                Button {
                    store.selectedSection = .accounts
                } label: {
                    Text("前往账号页导入备份")
                }
                .buttonStyle(HairlineSecondaryButtonStyle())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct HostStatusTile: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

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
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(installed ? .primary : .secondary)
                            StatusDot(color: dotColor, size: 6)
                        }
                        Text(running ? "运行中" : (installed ? "已安装" : "未检测到安装"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }

                    Spacer(minLength: 4)

                    if installed && !store.accounts.isEmpty {
                        Menu {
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
                                Button("\(acc.email)  (G \(g5) · C \(c5))") {
                                    Task { await store.switchAccount(id: acc.id, target: host) }
                                }
                            }
                        } label: {
                            Text("切号")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(
                                    AppleTokens.elevatedSurface(colorScheme),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
                                )
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .disabled(!canSwitch)
                    }
                }

                Text(status?.activeEmail ?? (installed ? "未绑定账号" : "可在设置中手动指定路径"))
                    .font(.system(size: 11.5))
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
