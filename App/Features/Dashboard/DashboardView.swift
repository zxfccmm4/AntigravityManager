import AntigravityCore
import SwiftUI

struct DashboardView: View {
    @Environment(AppStore.self) private var store

    /// When hosts are split-bound across multiple accounts, clicking a host tile focuses that host's bound account.
    @State private var focusedHost: TargetHost?
    @State private var showAllPoolAccounts: Bool = false

    private var spotlightAccount: Account? {
        if let focusedHost, let acc = store.account(forHost: focusedHost) {
            return acc
        }
        return store.primaryActiveAccount
    }

    private var healthyAccounts: [Account] {
        store.healthyAccountsSorted
    }

    private var restrictedAccounts: [Account] {
        store.restrictedAccountsSorted
    }

    private var tierMixSummary: String {
        let counts: [(String, Int)] = [
            ("ULTRA", store.accounts.filter { $0.tier == .ultra }.count),
            ("PRO", store.accounts.filter { $0.tier == .pro }.count),
            ("ENT", store.accounts.filter { $0.tier == .enterprise }.count),
            ("FREE", store.accounts.filter { $0.tier == .free }.count)
        ].filter { $0.1 > 0 }
        return counts.prefix(2).map { "\($0.1) \($0.0)" }.joined(separator: " · ")
    }

    private func poolStats(for pool: ModelPoolPreference) -> (fullCount: Int, lowCount: Int, fiveAvg: Int?, weeklyAvg: Int?) {
        let window = store.config.quotaDisplayWindow
        var full = 0
        var low = 0
        var fiveVals: [Double] = []
        var weekVals: [Double] = []
        for acc in healthyAccounts {
            let snap = acc.quota?.dualPoolSnapshot(for: pool)
            if let displayed = snap?.percent(for: window) {
                if displayed >= 99.5 { full += 1 }
                else if displayed < 15.0 { low += 1 }
            }
            if let five = snap?.fiveHourPercent {
                fiveVals.append(five)
            }
            if let week = snap?.weeklyPercent {
                weekVals.append(week)
            }
        }
        let fiveAvg = fiveVals.isEmpty ? nil : Int((fiveVals.reduce(0, +) / Double(fiveVals.count)).rounded())
        let weekAvg = weekVals.isEmpty ? nil : Int((weekVals.reduce(0, +) / Double(weekVals.count)).rounded())
        return (full, low, fiveAvg, weekAvg)
    }

    private struct CoolingWindowItem: Identifiable {
        let id: String
        let account: Account
        let pool: ModelPoolIconView.Pool
        let percent: Double
        let resetDate: Date
        let resetISO: String
    }

    private var upcomingResets: [CoolingWindowItem] {
        let now = Date()
        var items: [CoolingWindowItem] = []
        let poolPairs: [(ModelPoolPreference, ModelPoolIconView.Pool)] = [
            (.gemini, .gemini),
            (.claude, .claude)
        ]
        for acc in healthyAccounts {
            guard let q = acc.quota else { continue }
            for (pref, iconPool) in poolPairs {
                let snap = q.dualPoolSnapshot(for: pref)
                if let pct = snap.fiveHourPercent,
                   pct < 99.5,
                   let iso = snap.fiveHourResetTime,
                   let date = AppFormatters.parseISO(iso),
                   date > now {
                    items.append(
                        CoolingWindowItem(
                            id: "\(acc.id)-\(pref == .gemini ? "g" : "c")",
                            account: acc,
                            pool: iconPool,
                            percent: pct,
                            resetDate: date,
                            resetISO: iso
                        )
                    )
                }
            }
        }
        return items.sorted { lhs, rhs in
            if lhs.resetDate != rhs.resetDate { return lhs.resetDate < rhs.resetDate }
            return lhs.percent < rhs.percent
        }
    }

    private var lowQuotaAccountCount: Int {
        healthyAccounts.filter { acc in
            let g = acc.quota?.dualPoolSnapshot(for: .gemini).fiveHourPercent ?? 100
            let c = acc.quota?.dualPoolSnapshot(for: .claude).fiveHourPercent ?? 100
            return min(g, c) < 15.0
        }.count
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

                    fleetOperationalStage
                        .staggeredEntrance(index: 3)

                    todayTelemetryDigestSection
                        .staggeredEntrance(index: 4)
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
        let restricted = restrictedAccounts.count
        let healthyRatio = total > 0 ? Double(healthy) / Double(total) : 0
        let geminiPct = Int(store.avgGeminiPercentage.rounded())
        let claudePct = Int(store.avgClaudePercentage.rounded())
        let window = store.config.quotaDisplayWindow
        let geminiStats = poolStats(for: .gemini)
        let claudeStats = poolStats(for: .claude)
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
                } footnote: {
                    HStack(spacing: 5) {
                        if restricted > 0 {
                            Text("\(restricted) 异常")
                                .foregroundStyle(AppleTokens.critical)
                        } else {
                            Text("全部健康")
                                .foregroundStyle(AppleTokens.healthy)
                        }
                        if !tierMixSummary.isEmpty {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text(tierMixSummary)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                HairlineDivider(vertical: true)
                    .frame(height: 46)

                kpiColumn(label: "Gemini 均值 · \(window.shortTag)") {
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
                } footnote: {
                    HStack(spacing: 5) {
                        Text("\(geminiStats.fullCount) 满额")
                            .foregroundStyle(.secondary)
                        if geminiStats.lowCount > 0 {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text("\(geminiStats.lowCount) 低额")
                                .foregroundStyle(AppleTokens.warning)
                        } else if window == .weekly, let f5 = geminiStats.fiveAvg {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text("5h \(f5)%")
                                .foregroundStyle(.tertiary)
                        } else if let wk = geminiStats.weeklyAvg {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text("7d \(wk)%")
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                HairlineDivider(vertical: true)
                    .frame(height: 46)

                kpiColumn(label: "Claude 均值 · \(window.shortTag)") {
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
                } footnote: {
                    HStack(spacing: 5) {
                        Text("\(claudeStats.fullCount) 满额")
                            .foregroundStyle(.secondary)
                        if claudeStats.lowCount > 0 {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text("\(claudeStats.lowCount) 低额")
                                .foregroundStyle(AppleTokens.warning)
                        } else if window == .weekly, let f5 = claudeStats.fiveAvg {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text("5h \(f5)%")
                                .foregroundStyle(.tertiary)
                        } else if let wk = claudeStats.weeklyAvg {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text("7d \(wk)%")
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                HairlineDivider(vertical: true)
                    .frame(height: 46)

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
                } footnote: {
                    if telemetry.totalTurns > 0 {
                        HStack(spacing: 5) {
                            Text(String(format: "缓存 %.0f%%", telemetry.cacheHitRate))
                                .foregroundStyle(AppleTokens.healthy)
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text(String(format: "%.0f tok/s", telemetry.avgTps))
                                .foregroundStyle(.tertiary)
                        }
                    } else {
                        Text("暂无今日对话")
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.vertical, 6)

            HairlineDivider()
                .padding(.top, 8)
        }
    }

    private func kpiColumn<Value: View, Footnote: View>(
        label: String,
        @ViewBuilder value: () -> Value,
        @ViewBuilder footnote: () -> Footnote
    ) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            value()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            footnote()
                .font(.caption2)
                .monospacedDigit()
                .lineLimit(1)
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
                            if let badge = active?.restrictionBadgeText {
                                SemanticMicroPill(text: badge, color: AppleTokens.critical)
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
                        compact: false,
                        displayWindow: store.config.quotaDisplayWindow
                    )

                    HairlineDivider()
                        .opacity(0.6)

                    DualTrackPoolView(
                        pool: .claude,
                        poolName: "Claude 配额池",
                        tint: AppleTokens.claudeTint,
                        snapshot: cSnap,
                        compact: false,
                        displayWindow: store.config.quotaDisplayWindow
                    )
                }

                if let acc = active {
                    HStack(spacing: 8) {
                        Text("优先级 P\(acc.priority)")
                            .monospacedDigit()
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text("上次同步 \(AppFormatters.relativeDate(timestamp: acc.quota?.lastUpdated ?? 0))")
                        if let checked = acc.banCheckedAt {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text("风控探测 \(AppFormatters.relativeDate(timestamp: checked))")
                        }
                        if let reason = acc.restrictionReason {
                            Text("·")
                                .foregroundStyle(.quaternary)
                            Text(reason)
                                .foregroundStyle(AppleTokens.critical)
                                .lineLimit(1)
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

    // MARK: - Smart Pick Dispatch Panel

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
                    HStack {
                        Text("最佳候选")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Spacer()
                        if let rec {
                            let window = store.config.quotaDisplayWindow
                            let gVal = rec.account.quota?.dualPoolSnapshot(for: .gemini).percent(for: window)
                            let cVal = rec.account.quota?.dualPoolSnapshot(for: .claude).percent(for: window)
                            HStack(spacing: 6) {
                                Text("G \(AppFormatters.quotaPercent(gVal))")
                                    .foregroundStyle(AppleTokens.geminiTint)
                                Text("C \(AppFormatters.quotaPercent(cVal))")
                                    .foregroundStyle(AppleTokens.claudeTint)
                            }
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                        }
                    }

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
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .menuIndicator(.hidden)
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
                    boundAccount: store.account(forHost: host),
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

    // MARK: - 4. Fleet Quota Standings + Cooling Resets & Health Guard

    private var fleetOperationalStage: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                accountPoolOverviewCard
                    .frame(maxWidth: .infinity)
                VStack(spacing: 12) {
                    upcomingResetsCard
                    healthAndGuardCard
                }
                .frame(width: 312)
            }
            .frame(minWidth: 740)

            VStack(spacing: 14) {
                accountPoolOverviewCard
                upcomingResetsCard
                healthAndGuardCard
            }
        }
    }

    private var accountPoolOverviewCard: some View {
        let healthy = healthyAccounts
        let displayed = showAllPoolAccounts ? healthy : Array(healthy.prefix(6))
        let hasMore = healthy.count > 6

        return PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 15, leading: 16, bottom: 13, trailing: 16)
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("账号池配额态势")
                        .font(.headline)

                    SemanticMicroPill(
                        text: "\(healthy.count) 可用",
                        color: healthy.isEmpty ? AppleTokens.critical : AppleTokens.healthy
                    )

                    Spacer()

                    if hasMore {
                        Button(showAllPoolAccounts ? "收起" : "展开全部 (\(healthy.count))") {
                            withAnimation(.easeOut(duration: 0.16)) {
                                showAllPoolAccounts.toggle()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                    }

                    Button {
                        store.selectedSection = .accounts
                    } label: {
                        HStack(spacing: 3) {
                            Text("全部账号")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                if displayed.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppleTokens.warning)
                        Text("当前没有可用的健康账号，请检查受限状态或添加新账号。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 16)
                } else {
                    HStack(spacing: 10) {
                        Text("账号")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 4) {
                            ModelPoolIconView(pool: .gemini, size: 12)
                            Text("Gemini")
                        }
                        .frame(width: 112, alignment: .leading)
                        HStack(spacing: 4) {
                            ModelPoolIconView(pool: .claude, size: 12)
                            Text("Claude")
                        }
                        .frame(width: 112, alignment: .leading)
                        Text("操作")
                            .frame(width: 54, alignment: .trailing)
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 6)

                    HairlineDivider()

                    VStack(spacing: 0) {
                        ForEach(Array(displayed.enumerated()), id: \.element.id) { index, acc in
                            DashboardPoolAccountRow(
                                account: acc,
                                activeHosts: store.activeHosts(for: acc)
                            )
                            if index < displayed.count - 1 {
                                HairlineDivider()
                                    .opacity(0.6)
                                    .padding(.leading, 38)
                            }
                        }
                    }
                }
            }
        }
    }

    private var upcomingResetsCard: some View {
        let resets = Array(upcomingResets.prefix(5))

        return PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("即将恢复")
                        .font(.subheadline.weight(.semibold))
                    if !resets.isEmpty {
                        SemanticMicroPill(text: "\(upcomingResets.count) 个窗口", color: AppleTokens.geminiTint)
                    }
                    Spacer()
                    Text("5h 冷却")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                if resets.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(AppleTokens.healthy)
                        Text("所有健康账号 5h 窗口满额，暂无冷却中配额")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    VStack(spacing: 7) {
                        ForEach(resets) { item in
                            Button {
                                store.navigateToAccountDetail(item.account.id)
                            } label: {
                                HStack(spacing: 8) {
                                    ModelPoolIconView(pool: item.pool, size: 13)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(store.menuBarDisplayEmail(item.account.email))
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Text(item.pool == .gemini ? "Gemini 5h" : "Claude 5h")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }

                                    Spacer(minLength: 4)

                                    Text(AppFormatters.quotaPercent(item.percent))
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(AppleTokens.quotaTextColor(for: item.percent))
                                        .frame(minWidth: 34, alignment: .trailing)

                                    Text(AppFormatters.countdown(fromISO: item.resetISO, remainingPercent: item.percent) ?? "—")
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(AppleTokens.elevatedSurface, in: Capsule())
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var healthAndGuardCard: some View {
        let restricted = restrictedAccounts
        let healthyCount = healthyAccounts.count
        let lowCount = lowQuotaAccountCount

        return PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 6) {
                    Text("健康监控与守护")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        Task { await store.probeAllBans() }
                    } label: {
                        HStack(spacing: 4) {
                            if store.isProbingAllBans {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: "shield.lefthalf.filled")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            Text(store.isProbingAllBans ? "检测中" : "封禁巡检")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(store.isProbingAllBans || store.isRefreshingAll)
                }

                HStack(spacing: 6) {
                    healthStatChip(title: "健康", count: healthyCount, tint: AppleTokens.healthy)
                    healthStatChip(title: "低额", count: lowCount, tint: lowCount > 0 ? AppleTokens.warning : .secondary)
                    healthStatChip(title: "受限", count: restricted.count, tint: restricted.isEmpty ? .secondary : AppleTokens.critical)
                }

                if !restricted.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(restricted.prefix(2)) { acc in
                            HStack(spacing: 7) {
                                Image(systemName: "exclamationmark.shield.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AppleTokens.critical)

                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 5) {
                                        Text(store.menuBarDisplayEmail(acc.email))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        if let badge = acc.restrictionBadgeText {
                                            SemanticMicroPill(text: badge, color: AppleTokens.critical)
                                        }
                                    }
                                    if let reason = acc.restrictionReason {
                                        Text(reason)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer(minLength: 4)

                                if let urlStr = acc.banAppealUrl ?? acc.validationUrl,
                                   let url = URL(string: urlStr) {
                                    Button(acc.banned ? "申诉" : "验证") {
                                        store.openURLInBrowser(url)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(AppleTokens.critical)
                                    .controlSize(.mini)
                                } else {
                                    Button("详情") {
                                        store.navigateToAccountDetail(acc.id)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(AppleTokens.critical.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(AppleTokens.critical.opacity(0.22), lineWidth: 0.75)
                            )
                        }

                        if restricted.count > 2 {
                            Button("查看全部 \(restricted.count) 个受限账号 →") {
                                store.selectedSection = .accounts
                            }
                            .buttonStyle(.plain)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(AppleTokens.critical)
                        }
                    }
                }

                HairlineDivider()

                Button {
                    store.selectedSection = .settings
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            StatusDot(
                                color: store.config.lowQuotaAlertEnabled ? AppleTokens.healthy : Color.secondary.opacity(0.4),
                                size: 5.5
                            )
                            Text(
                                store.config.lowQuotaAlertEnabled
                                    ? "低额守护：≤ \(store.config.autoSwitchThresholdPercent)% \(store.config.autoSwitchOnDepleted ? "自动热切" : "仅弹窗提醒")"
                                    : "低额守护：已关闭"
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }

                        HStack(spacing: 6) {
                            StatusDot(
                                color: store.config.quotaPollingEnabled ? AppleTokens.geminiTint : Color.secondary.opacity(0.4),
                                size: 5.5
                            )
                            Text(
                                store.config.quotaPollingEnabled
                                    ? "自动轮询：每 \(store.config.quotaPollingIntervalMinutes) 分钟全量同步"
                                    : "自动轮询：手动刷新"
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func healthStatChip(title: String, count: Int, tint: Color) -> some View {
        HStack(spacing: 5) {
            StatusDot(color: tint, size: 6)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Text("\(count)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(count > 0 ? tint : Color.secondary.opacity(0.6))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(AppleTokens.elevatedSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    // MARK: - 5. Today Telemetry Digest Section

    private var todayTelemetryDigestSection: some View {
        let snap = store.todayTelemetry

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionBarHeader(
                    title: "今日遥测速览",
                    detail: snap.totalTurns > 0
                        ? "已扫描 \(snap.scannedFiles) 个会话 · \(snap.totalTurns) 轮对话"
                        : "本地只读解析 Antigravity 对话记录"
                )
                Button {
                    store.selectedSection = .telemetry
                } label: {
                    HStack(spacing: 3) {
                        Text("完整遥测")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
            }

            PrecisionSurface(
                cornerRadius: 12,
                padding: EdgeInsets(top: 15, leading: 18, bottom: 15, trailing: 18)
            ) {
                if snap.totalTurns == 0 {
                    HStack(spacing: 10) {
                        Image(systemName: "chart.bar.xaxis")
                            .foregroundStyle(.tertiary)
                        Text("今日暂无本地对话遥测数据，开始使用 Antigravity 后将自动汇总吞吐、缓存与模型分布。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 20) {
                            telemetryDigestLeft(snap)
                                .frame(maxWidth: .infinity)
                            HairlineDivider(vertical: true)
                                .frame(minHeight: 128)
                            telemetryTopModelsRight(snap)
                                .frame(width: 312)
                        }
                        .frame(minWidth: 720)

                        VStack(alignment: .leading, spacing: 16) {
                            telemetryDigestLeft(snap)
                            HairlineDivider()
                            telemetryTopModelsRight(snap)
                        }
                    }
                }
            }
        }
    }

    private func telemetryDigestLeft(_ snap: TelemetrySnapshot) -> some View {
        let total = max(1, snap.totalInputTokens + snap.totalOutputTokens + snap.totalCacheTokens + snap.totalThinkingTokens)
        let segments: [(label: String, count: UInt64, color: Color)] = [
            ("缓存", snap.totalCacheTokens, AppleTokens.healthy),
            ("输入", snap.totalInputTokens, AppleTokens.geminiTint),
            ("输出", snap.totalOutputTokens, AppleTokens.claudeTint),
            ("思考", snap.totalThinkingTokens, .purple)
        ].filter { $0.count > 0 }

        let peak = snap.hourlyBuckets.max(by: { $0.totalTokens < $1.totalTokens })
        let maxHourTokens = max(1, peak?.totalTokens ?? 1)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                telemetryMetricCell(label: "对话轮次", value: "\(snap.totalTurns)")
                telemetryMetricCell(label: "缓存命中", value: String(format: "%.1f%%", snap.cacheHitRate), valueColor: AppleTokens.healthy)
                telemetryMetricCell(label: "平均速率", value: String(format: "%.0f tok/s", snap.avgTps))
                telemetryMetricCell(
                    label: "平均首字",
                    value: snap.avgTtftMs > 0 ? String(format: "%.2fs", Double(snap.avgTtftMs) / 1000.0) : "—"
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(segments, id: \.label) { seg in
                            let ratio = CGFloat(seg.count) / CGFloat(total)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(seg.color)
                                .frame(width: max(4, (geo.size.width - CGFloat(max(0, segments.count - 1)) * 2) * ratio))
                        }
                    }
                }
                .frame(height: 6)

                HStack(spacing: 12) {
                    ForEach(segments, id: \.label) { seg in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(seg.color)
                                .frame(width: 6, height: 6)
                            Text("\(seg.label) \(AppFormatters.compactCount(seg.count))")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("24 小时活跃分布")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let peak, peak.totalTokens > 0 {
                        Text(String(format: "峰值 %02d:00 · %@", peak.hour, AppFormatters.compactCount(peak.totalTokens)))
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }

                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(snap.hourlyBuckets) { bucket in
                        let ratio = Double(bucket.totalTokens) / Double(maxHourTokens)
                        let isPeak = peak?.hour == bucket.hour && bucket.totalTokens > 0
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(
                                bucket.totalTokens == 0
                                    ? AppleTokens.elevatedSurface
                                    : (isPeak ? AppleTokens.geminiTint : AppleTokens.geminiTint.opacity(0.45))
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: bucket.totalTokens == 0 ? 3 : max(5, CGFloat(ratio) * 32))
                            .help(String(format: "%02d:00 · %@ tokens · %llu 轮", bucket.hour, AppFormatters.compactCount(bucket.totalTokens), bucket.turns))
                    }
                }
                .frame(height: 34, alignment: .bottom)
            }
        }
    }

    private func telemetryMetricCell(label: String, value: String, valueColor: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func telemetryTopModelsRight(_ snap: TelemetrySnapshot) -> some View {
        let topModels = Array(snap.models.prefix(4))
        let maxTokens = max(1, topModels.map(\.totalTokens).max() ?? 1)

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("今日模型用量 Top \(topModels.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Tokens · 轮次")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if topModels.isEmpty {
                Text("暂无模型明细")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 8) {
                    ForEach(topModels) { model in
                        let isClaude = model.model.lowercased().contains("claude")
                        let tint = isClaude ? AppleTokens.claudeTint : AppleTokens.geminiTint
                        let ratio = Double(model.totalTokens) / Double(maxTokens)

                        VStack(alignment: .leading, spacing: 3.5) {
                            HStack(spacing: 6) {
                                Text(model.model)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(AppFormatters.compactCount(model.totalTokens))
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                Text("· \(model.turns) 轮")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.tertiary)
                            }

                            PrecisionProgressBar(
                                progress: ratio,
                                tint: tint,
                                height: 3.5,
                                animateOnAppear: false
                            )
                        }
                    }
                }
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

// MARK: - Dashboard Compact Pool Row

private struct DashboardPoolAccountRow: View {
    @Environment(AppStore.self) private var store

    let account: Account
    let activeHosts: [TargetHost]

    @State private var isHovered = false

    var body: some View {
        let empty = DualPoolWindowSnapshot()
        let gSnap = account.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = account.quota?.dualPoolSnapshot(for: .claude) ?? empty
        let isActive = !activeHosts.isEmpty

        HStack(spacing: 10) {
            HStack(spacing: 8) {
                AccountMonogramView(
                    email: account.email,
                    restricted: account.isRestricted,
                    size: 24,
                    isActive: isActive,
                    masked: store.isAccountMasked
                )

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(store.displayTitle(for: account))
                            .font(.callout.weight(isActive ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        TierPillBadge(tier: account.tier)
                    }
                    Text(store.menuBarDisplayEmail(account.email))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            TabularDualTrackCell(
                snapshot: gSnap,
                tint: AppleTokens.geminiTint,
                narrow: true,
                displayWindow: store.config.quotaDisplayWindow
            )
            .frame(width: 112)

            TabularDualTrackCell(
                snapshot: cSnap,
                tint: AppleTokens.claudeTint,
                narrow: true,
                displayWindow: store.config.quotaDisplayWindow
            )
            .frame(width: 112)

            Group {
                if isActive {
                    SemanticMicroPill(text: "当前", color: AppleTokens.healthy)
                } else {
                    Button("热切") {
                        Task { await store.switchAccount(id: account.id, target: .all) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(store.switchingHost != nil)
                }
            }
            .frame(width: 54, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .background(isHovered ? AppleTokens.hoverSurface : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            store.navigateToAccountDetail(account.id)
        }
    }
}

// MARK: - Host Status Tile

private struct HostStatusTile: View {
    @Environment(AppStore.self) private var store

    let host: TargetHost
    let status: HostActiveStatus?
    let boundAccount: Account?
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
                                let window = store.config.quotaDisplayWindow
                                let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
                                let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
                                let gText = AppFormatters.quotaPercent(gs.percent(for: window))
                                let cText = AppFormatters.quotaPercent(cs.percent(for: window))
                                Button("\(store.displayEmail(acc.email))  (G \(gText) · C \(cText))") {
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

                HStack(spacing: 6) {
                    Text(store.displayEmail(status?.activeEmail) ?? (installed ? "未绑定账号" : "可在设置中手动指定路径"))
                        .font(.caption)
                        .foregroundStyle(status?.activeEmail != nil ? .secondary : .tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    if let acc = boundAccount {
                        if let badge = acc.restrictionBadgeText {
                            SemanticMicroPill(text: badge, color: AppleTokens.critical)
                        } else {
                            let window = store.config.quotaDisplayWindow
                            let gVal = acc.quota?.dualPoolSnapshot(for: .gemini).percent(for: window)
                            let cVal = acc.quota?.dualPoolSnapshot(for: .claude).percent(for: window)
                            HStack(spacing: 4) {
                                Text("G \(AppFormatters.quotaPercent(gVal))")
                                    .foregroundStyle(AppleTokens.geminiTint)
                                Text("C \(AppFormatters.quotaPercent(cVal))")
                                    .foregroundStyle(AppleTokens.claudeTint)
                            }
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .fixedSize()
                        }
                    }
                }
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
