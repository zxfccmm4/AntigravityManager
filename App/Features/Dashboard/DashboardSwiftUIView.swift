import AntigravityCore
import AppKit
import SwiftUI

/// Pulse-style 3×3 Bento Overview Dashboard:
/// - Clean inline header (`概览` + active account subtitle + segmented period pills + circular action buttons)
/// - Top 2 rows: 6 colored metric cards with huge numerals, 3-column mini stats, and LED dot-matrix graphs
/// - Bottom row: 3 rich cards — Quota Composition Donut, Account Pool Treemap, Ranked Quota Bars
struct DashboardSwiftUIView: View {
    let store: AppStore
    @Environment(\.colorScheme) private var scheme
    @State private var treemapAppeared = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    private var activeAccount: Account? { store.primaryActiveAccount }

    private var activeGemini: DualPoolWindowSnapshot {
        activeAccount?.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
    }

    private var activeClaude: DualPoolWindowSnapshot {
        activeAccount?.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Pulse Inline Page Header
                PulsePageHeader(
                    title: "概览",
                    subtitle: headerSubtitle
                ) {
                    HStack(spacing: 8) {
                        PulsePillSegmented(
                            options: QuotaDisplayWindow.allCases,
                            selection: Binding(
                                get: { store.config.quotaDisplayWindow },
                                set: { w in store.updateConfig { $0.quotaDisplayWindow = w } }
                            ),
                            label: \.displayName
                        )

                        PulseCircleButton(
                            symbol: store.isAccountMasked ? "eye.slash" : "eye",
                            helpText: store.isAccountMasked ? "关闭账号隐私打码 (⇧⌘P)" : "开启账号隐私打码 (⇧⌘P)"
                        ) {
                            store.toggleAccountMasking()
                        }

                        PulseCircleButton(
                            symbol: "bolt.fill",
                            helpText: "一键智能热切全部宿主",
                            isDisabled: store.recommendation == nil || store.switchingHost != nil
                        ) {
                            Task { await store.smartSwitch(target: .all) }
                        }

                        PulseCircleButton(
                            symbol: "arrow.clockwise",
                            helpText: "刷新全部账号配额 (⌘R)",
                            isDisabled: store.isRefreshingAll
                        ) {
                            Task { await store.refreshAllQuotas() }
                        }
                    }
                }
                .padding(.top, 2)

                // Top 6 Pulse Metric Cards (2 rows × 3 columns)
                LazyVGrid(columns: columns, spacing: 12) {
                    geminiFiveHourCard
                    claudeFiveHourCard
                    accountPoolHealthCard
                    weeklyQuotaCard
                    hostsStatusCard
                    telemetrySummaryCard
                }

                // Bottom Row: 3 Rich Analytical Cards (exact Pulse bottom row)
                LazyVGrid(columns: columns, spacing: 12) {
                    quotaCompositionDonutCard
                    accountTreemapCard
                    rankedAccountsCard
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .background(PulseTheme.canvasBackground(scheme))
    }

    private var headerSubtitle: String {
        if let active = activeAccount {
            let syncText = store.lastRefreshDate.map { "同步于 \(AppFormatters.relativeDate(date: $0))" } ?? "实时监控"
            return "\(store.displayEmail(active.email)) · \(syncText)"
        }
        return "尚未绑定账号 · 点击账号池添加"
    }

    // MARK: - Row 1 Cards

    private var geminiFiveHourCard: some View {
        let pct = activeGemini.fiveHourPercent
        let resetText = AppFormatters.countdown(fromISO: activeGemini.fiveHourResetTime, remainingPercent: pct) ?? "—"
        let poolSeries = healthyAccountsSeries { $0.quota?.dualPoolSnapshot(for: .gemini).fiveHourPercent }
        let lowSeries = poolSeries.map { $0 < 0.25 ? 0.2 : 0.0 }

        return Button {
            store.selectedSection = .accounts
        } label: {
            PulseCard {
                VStack(alignment: .leading, spacing: 12) {
                    PulseCardHeader(icon: "sparkles", title: "Gemini 5h", tint: PulseTheme.blue, showChevron: true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前剩余")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(pct.map { "\(Int($0.rounded()))" } ?? "—")
                                .font(.system(size: 30, weight: .bold))
                                .monospacedDigit()
                            Text("%")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let pct {
                                PulseStatusPill(
                                    text: pct >= 30 ? "正常" : (pct >= 15 ? "偏低" : "告急"),
                                    tint: pct >= 30 ? PulseTheme.green : (pct >= 15 ? PulseTheme.amber : PulseTheme.red),
                                    symbol: pct >= 30 ? "checkmark" : "exclamationmark"
                                )
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        PulseMiniStat(label: "池均", value: AppFormatters.quotaPercent(store.avgGeminiPercentage))
                        PulseMiniStat(label: "7天", value: AppFormatters.quotaPercent(activeGemini.weeklyPercent))
                        PulseMiniStat(label: "重置", value: resetText)
                    }

                    PulseDotMatrixView(
                        primaryValues: poolSeries,
                        secondaryValues: lowSeries,
                        primaryColor: PulseTheme.blue,
                        secondaryColor: PulseTheme.red,
                        rows: 5,
                        columns: 28
                    )
                    .frame(height: 52)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var claudeFiveHourCard: some View {
        let pct = activeClaude.fiveHourPercent
        let resetText = AppFormatters.countdown(fromISO: activeClaude.fiveHourResetTime, remainingPercent: pct) ?? "—"
        let poolSeries = healthyAccountsSeries { $0.quota?.dualPoolSnapshot(for: .claude).fiveHourPercent }
        let accentSeries = poolSeries.map { $0 > 0 ? 0.18 : 0.0 }

        return Button {
            store.selectedSection = .accounts
        } label: {
            PulseCard {
                VStack(alignment: .leading, spacing: 12) {
                    PulseCardHeader(icon: "cpu", title: "Claude 5h", tint: PulseTheme.green, showChevron: true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前剩余")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(pct.map { "\(Int($0.rounded()))" } ?? "—")
                                .font(.system(size: 30, weight: .bold))
                                .monospacedDigit()
                            Text("%")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let pct {
                                PulseStatusPill(
                                    text: pct >= 30 ? "正常" : (pct >= 15 ? "偏低" : "告急"),
                                    tint: pct >= 30 ? PulseTheme.green : (pct >= 15 ? PulseTheme.amber : PulseTheme.red),
                                    symbol: pct >= 30 ? "checkmark" : "exclamationmark"
                                )
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        PulseMiniStat(label: "池均", value: AppFormatters.quotaPercent(store.avgClaudePercentage))
                        PulseMiniStat(label: "7天", value: AppFormatters.quotaPercent(activeClaude.weeklyPercent))
                        PulseMiniStat(label: "重置", value: resetText)
                    }

                    PulseDotMatrixView(
                        primaryValues: poolSeries,
                        secondaryValues: accentSeries,
                        primaryColor: PulseTheme.green,
                        secondaryColor: PulseTheme.amber,
                        rows: 5,
                        columns: 28
                    )
                    .frame(height: 52)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var accountPoolHealthCard: some View {
        let total = store.accounts.count
        let healthy = store.healthyAccountCount
        let ratio = total > 0 ? Int((Double(healthy) / Double(total) * 100).rounded()) : 0
        let avgAll = (store.avgGeminiPercentage + store.avgClaudePercentage) / 2.0
        let fullCount = store.accounts.filter { acc in
            guard !acc.isRestricted else { return false }
            let g = acc.quota?.geminiPercentage(for: store.config.quotaDisplayWindow) ?? 0
            let c = acc.quota?.claudePercentage(for: store.config.quotaDisplayWindow) ?? 0
            return g >= 95 && c >= 95
        }.count
        let series = healthyAccountsSeries { acc in
            let g = acc.quota?.geminiPercentage(for: store.config.quotaDisplayWindow) ?? 0
            let c = acc.quota?.claudePercentage(for: store.config.quotaDisplayWindow) ?? 0
            return (g + c) / 2.0
        }

        return Button {
            store.selectedSection = .accounts
        } label: {
            PulseCard {
                VStack(alignment: .leading, spacing: 12) {
                    PulseCardHeader(icon: "person.2.fill", title: "账号池", tint: PulseTheme.pink, showChevron: true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("可用账号，共 \(total) 个")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(healthy)")
                                .font(.system(size: 30, weight: .bold))
                                .monospacedDigit()
                            Text("/ \(total) 可用")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 8) {
                        PulseMiniStat(label: "可用率", value: "\(ratio)%")
                        PulseMiniStat(label: "满额账号", value: "\(fullCount) 个")
                        PulseMiniStat(label: "综合均额", value: "\(Int(avgAll.rounded()))%")
                    }

                    PulseDotMatrixView(
                        primaryValues: series,
                        primaryColor: PulseTheme.pink,
                        rows: 5,
                        columns: 28
                    )
                    .frame(height: 52)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Row 2 Cards

    private var weeklyQuotaCard: some View {
        let g7 = activeGemini.weeklyPercent
        let c7 = activeClaude.weeklyPercent
        let bottleneck = [g7, c7].compactMap { $0 }.min()
        let resetText = AppFormatters.countdown(fromISO: activeGemini.weeklyResetTime ?? activeClaude.weeklyResetTime, remainingPercent: bottleneck) ?? "—"
        let series = healthyAccountsSeries { acc in
            let g = acc.quota?.dualPoolSnapshot(for: .gemini).weeklyPercent
            let c = acc.quota?.dualPoolSnapshot(for: .claude).weeklyPercent
            return [g, c].compactMap { $0 }.min()
        }

        return Button {
            store.selectedSection = .accounts
        } label: {
            PulseCard {
                VStack(alignment: .leading, spacing: 12) {
                    PulseCardHeader(icon: "calendar.badge.clock", title: "7 天周期", tint: PulseTheme.amber, showChevron: true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前账号周额度短板")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(bottleneck.map { "\(Int($0.rounded()))" } ?? "—")
                                .font(.system(size: 30, weight: .bold))
                                .monospacedDigit()
                            Text("%")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 8) {
                        PulseMiniStat(label: "Gemini 7d", value: AppFormatters.quotaPercent(g7))
                        PulseMiniStat(label: "Claude 7d", value: AppFormatters.quotaPercent(c7))
                        PulseMiniStat(label: "重置", value: resetText)
                    }

                    PulseDotMatrixView(
                        primaryValues: series,
                        secondaryValues: series.map { $0 > 0 ? 0.16 : 0 },
                        primaryColor: PulseTheme.amber,
                        secondaryColor: PulseTheme.cyan,
                        rows: 5,
                        columns: 28
                    )
                    .frame(height: 52)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var hostsStatusCard: some View {
        let running = store.runningHostsCount
        let installed = store.installedHostsCount
        let hostBars: [Double] = TargetHost.individualHosts.flatMap { host -> [Double] in
            let s = store.hostStatus(for: host)
            let v: Double = (s?.running == true) ? 0.92 : ((s?.installed == true) ? 0.45 : 0.08)
            return [v, v]
        }

        return PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                PulseCardHeader(icon: "network", title: "本地宿主", tint: PulseTheme.cyan, showChevron: false) {
                    Text(store.isSplitHostBound ? "分绑模式" : "同步绑定")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("运行中，已检测 \(installed)/4")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(running)")
                            .font(.system(size: 30, weight: .bold))
                            .monospacedDigit()
                        Text("/ \(max(installed, 1)) 宿主")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 8) {
                    ForEach(TargetHost.individualHosts.prefix(3)) { host in
                        let st = store.hostStatus(for: host)
                        PulseMiniStat(
                            label: host.displayName,
                            value: st?.running == true ? "运行中" : (st?.installed == true ? "就绪" : "未装"),
                            valueColor: st?.running == true ? PulseTheme.green : .primary
                        )
                    }
                }

                PulseDotMatrixView(
                    primaryValues: hostBars,
                    primaryColor: PulseTheme.cyan,
                    rows: 5,
                    columns: 28
                )
                .frame(height: 52)
            }
        }
    }

    private var telemetrySummaryCard: some View {
        let t = store.todayTelemetry
        let hourly = normalizedHourlyTokens(t.hourlyBuckets)

        return Button {
            store.selectedSection = .telemetry
        } label: {
            PulseCard {
                VStack(alignment: .leading, spacing: 12) {
                    PulseCardHeader(icon: "bolt.fill", title: "今日遥测", tint: PulseTheme.green, showChevron: true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地零代理 Token 消耗")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(AppFormatters.compactCount(t.totalTokens))
                                .font(.system(size: 30, weight: .bold))
                                .monospacedDigit()
                            Text("tok")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 8) {
                        PulseMiniStat(label: "缓存命中", value: "\(Int(t.cacheHitRate.rounded()))%")
                        PulseMiniStat(label: "平均速率", value: "\(Int(t.avgTps.rounded())) t/s")
                        PulseMiniStat(label: "对话轮次", value: "\(t.totalTurns)")
                    }

                    PulseDotMatrixView(
                        primaryValues: hourly,
                        primaryColor: PulseTheme.green,
                        rows: 5,
                        columns: 28
                    )
                    .frame(height: 52)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Row 3 Rich Cards (Exact Pulse Bottom Row)

    private var quotaCompositionDonutCard: some View {
        let g5 = activeGemini.fiveHourPercent ?? 0
        let c5 = activeClaude.fiveHourPercent ?? 0
        let g7 = activeGemini.weeklyPercent ?? 0
        let c7 = activeClaude.weeklyPercent ?? 0
        let avgPct = Int(((g5 + c5 + g7 + c7) / 4.0).rounded())

        let segments: [PulseDonutSegment] = [
            PulseDonutSegment(label: "Gemini 5h", value: max(1, g5), valueText: AppFormatters.quotaPercent(activeGemini.fiveHourPercent), color: PulseTheme.green),
            PulseDonutSegment(label: "Claude 5h", value: max(1, c5), valueText: AppFormatters.quotaPercent(activeClaude.fiveHourPercent), color: PulseTheme.amber),
            PulseDonutSegment(label: "Gemini 7d", value: max(1, g7), valueText: AppFormatters.quotaPercent(activeGemini.weeklyPercent), color: PulseTheme.cyan),
            PulseDonutSegment(label: "Claude 7d", value: max(1, c7), valueText: AppFormatters.quotaPercent(activeClaude.weeklyPercent), color: PulseTheme.slate),
            PulseDonutSegment(label: "池均健康", value: max(1, (store.avgGeminiPercentage + store.avgClaudePercentage) / 2.0), valueText: "\(Int(((store.avgGeminiPercentage + store.avgClaudePercentage) / 2.0).rounded()))%", color: PulseTheme.blue)
        ]

        return PulseCard {
            VStack(alignment: .leading, spacing: 14) {
                PulseCardHeader(icon: "chart.pie.fill", title: "配额构成", tint: PulseTheme.green)

                HStack(spacing: 16) {
                    PulseDonutChart(
                        segments: segments,
                        centerValue: "\(avgPct)%",
                        centerSubtitle: "综合余量",
                        size: 98,
                        lineWidth: 11
                    )

                    VStack(spacing: 8) {
                        ForEach(segments) { seg in
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(seg.color)
                                    .frame(width: 7, height: 7)
                                Text(seg.label)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(seg.valueText)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private var accountTreemapCard: some View {
        let topAccounts = Array(store.healthyAccountsSorted.prefix(5))

        return PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                PulseCardHeader(icon: "square.grid.2x2.fill", title: "账号额度分布", tint: PulseTheme.green) {
                    Text("共 \(store.healthyAccountCount) 可用")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if topAccounts.isEmpty {
                    Text("暂无可用账号")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 126)
                } else {
                    HStack(spacing: 6) {
                        // Left large primary tile (like Pulse's largest App tile)
                        if let first = topAccounts.first {
                            treemapTile(for: first, large: true, index: 0)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        // Middle column (2 stacked tiles)
                        if topAccounts.count > 1 {
                            VStack(spacing: 6) {
                                treemapTile(for: topAccounts[1], large: false, index: 1)
                                if topAccounts.count > 2 {
                                    treemapTile(for: topAccounts[2], large: false, index: 2)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        // Right column (2 stacked tiles)
                        if topAccounts.count > 3 {
                            VStack(spacing: 6) {
                                treemapTile(for: topAccounts[3], large: false, index: 3)
                                if topAccounts.count > 4 {
                                    treemapTile(for: topAccounts[4], large: false, index: 4)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(height: 132)
                    .onAppear {
                        treemapAppeared = false
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.78).delay(0.06)) {
                            treemapAppeared = true
                        }
                    }
                    .onDisappear {
                        treemapAppeared = false
                    }
                }
            }
        }
    }

    private func treemapTile(for acc: Account, large: Bool, index: Int) -> some View {
        let g = acc.quota?.geminiPercentage(for: store.config.quotaDisplayWindow)
        let c = acc.quota?.claudePercentage(for: store.config.quotaDisplayWindow)
        let isBound = !store.activeHosts(for: acc).isEmpty

        return Button {
            store.selectedAccountDetailId = acc.id
            store.selectedSection = .accounts
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isBound ? PulseTheme.blue.opacity(0.22) : Color.primary.opacity(0.08))
                        Text(store.isAccountMasked ? "•" : String(acc.email.prefix(1)).uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(isBound ? PulseTheme.blue : .primary)
                    }
                    .frame(width: 20, height: 20)

                    Spacer()

                    if isBound {
                        Circle()
                            .fill(PulseTheme.green)
                            .frame(width: 5.5, height: 5.5)
                    }
                }

                Spacer(minLength: 2)

                Text(store.menuBarDisplayEmail(acc.email))
                    .font(.system(size: large ? 11.5 : 10.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text("G \(AppFormatters.quotaPercent(g)) · C \(AppFormatters.quotaPercent(c))")
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(PulseTheme.cardElevatedBackground(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isBound ? PulseTheme.blue.opacity(0.4) : PulseTheme.cardBorder(scheme), lineWidth: 0.6)
            )
            .contentShape(Rectangle())
            .scaleEffect(treemapAppeared ? 1.0 : 0.88)
            .opacity(treemapAppeared ? 1.0 : 0.0)
            .animation(.spring(response: 0.52, dampingFraction: 0.78).delay(0.06 + Double(index) * 0.05), value: treemapAppeared)
        }
        .buttonStyle(.plain)
    }

    private var rankedAccountsCard: some View {
        let top = Array(store.healthyAccountsSorted.prefix(5))

        return PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                PulseCardHeader(icon: "bolt.fill", title: "账号配额排行", tint: PulseTheme.yellow) {
                    Text("点击热切")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if top.isEmpty {
                    Text("暂无可用账号")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 126)
                } else {
                    VStack(spacing: 9) {
                        ForEach(top) { acc in
                            let g = acc.quota?.geminiPercentage(for: store.config.quotaDisplayWindow) ?? 0
                            let c = acc.quota?.claudePercentage(for: store.config.quotaDisplayWindow) ?? 0
                            let score = (g + c) / 200.0
                            let isBound = !store.activeHosts(for: acc).isEmpty

                            Button {
                                Task { await store.switchAccount(id: acc.id, target: .all) }
                            } label: {
                                VStack(spacing: 4) {
                                    HStack(spacing: 7) {
                                        Image(systemName: isBound ? "checkmark.circle.fill" : "person.crop.circle")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(isBound ? PulseTheme.green : .secondary)

                                        Text(store.menuBarDisplayEmail(acc.email))
                                            .font(.system(size: 11.5, weight: isBound ? .semibold : .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)

                                        Spacer(minLength: 4)

                                        Text("G \(Int(g.rounded()))% · C \(Int(c.rounded()))%")
                                            .font(.system(size: 11))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }

                                    PulseThinBar(
                                        fraction: score,
                                        tint: isBound ? PulseTheme.yellow : PulseTheme.yellow.opacity(0.75),
                                        height: 3.5
                                    )
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(store.switchingHost != nil)
                        }
                    }
                    .frame(height: 132, alignment: .top)
                }
            }
        }
    }

    // MARK: - Series Helpers

    private func healthyAccountsSeries(_ extract: (Account) -> Double?) -> [Double] {
        let vals = store.healthyAccountsSorted.compactMap { acc -> Double? in
            guard let pct = extract(acc) else { return nil }
            return min(max(pct / 100.0, 0), 1)
        }
        return vals
    }

    private func normalizedHourlyTokens(_ buckets: [HourlyTelemetryBucket]) -> [Double] {
        let maxVal = max(1, buckets.map(\.totalTokens).max() ?? 1)
        return buckets.map { Double($0.totalTokens) / Double(maxVal) }
    }
}
