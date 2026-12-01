import AntigravityCore
import SwiftUI

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @State private var smartSwitchBounceTrigger = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                kpiGrid

                VStack(alignment: .leading, spacing: 12) {
                    AppleSectionHeader(title: "活跃账号与智能调度")
                    activeAccountCard
                        .staggeredEntrance(index: 4)
                    smartPickCard
                        .staggeredEntrance(index: 5)
                }

                VStack(alignment: .leading, spacing: 12) {
                    AppleSectionHeader(
                        title: "本地四宿主",
                        subtitle: "实时检测运行状态，点击切号即可对单宿主无感热切"
                    )
                    hostGrid
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 92)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .navigationTitle("概览")
    }

    // MARK: - 4 KPI Cards

    private var kpiGrid: some View {
        let healthy = store.healthyAccountCount
        let total = store.accounts.count
        let healthyRatio = total > 0 ? Double(healthy) / Double(total) : 0
        let geminiPct = store.avgGeminiPercentage
        let claudePct = store.avgClaudePercentage
        let telemetry = store.todayTelemetry

        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 190, maximum: 320), spacing: 14)],
            spacing: 14
        ) {
            DashboardKPICard(
                title: "可用账号",
                tint: .blue,
                valueText: "\(healthy)/\(total)",
                subtitle: total == 0 ? "尚未添加账号" : "健康 \(healthy) · 受限 \(total - healthy)",
                progress: healthyRatio
            ) {
                IconSquircleTile(symbol: "person.2.fill", tint: .blue, size: 26)
            }
            .staggeredEntrance(index: 0)

            DashboardKPICard(
                title: "Gemini 均值",
                tint: AppleTokens.geminiTint,
                valueText: "\(Int(geminiPct.rounded()))%",
                subtitle: "健康账号有效池余量",
                progress: geminiPct / 100.0
            ) {
                ModelPoolIconView(pool: .gemini, size: 26)
            }
            .staggeredEntrance(index: 1)

            DashboardKPICard(
                title: "Claude 均值",
                tint: AppleTokens.claudeTint,
                valueText: "\(Int(claudePct.rounded()))%",
                subtitle: "健康账号有效池余量",
                progress: claudePct / 100.0
            ) {
                ModelPoolIconView(pool: .claude, size: 26)
            }
            .staggeredEntrance(index: 2)

            DashboardKPICard(
                title: "今日 Token",
                tint: .green,
                valueText: AppFormatters.compactCount(telemetry.totalTokens),
                subtitle: String(format: "缓存 %.1f%% · %.0f tok/s", telemetry.cacheHitRate, telemetry.avgTps),
                progress: telemetry.cacheHitRate / 100.0
            ) {
                IconSquircleTile(symbol: "waveform.path.ecg", tint: .green, size: 26)
            }
            .staggeredEntrance(index: 3)
        }
    }

    // MARK: - Active Account Spotlight (Apple Health Dual-Ring + Dual-Window Panels)

    private var activeAccountCard: some View {
        let active = store.primaryActiveAccount
        let activeHosts = active.map { store.activeHosts(for: $0) } ?? []
        let empty = DualPoolWindowSnapshot()
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? empty

        return Button {
            if let acc = active {
                store.navigateToAccountDetail(acc.id)
            } else {
                store.isAddAccountSheetPresented = true
            }
        } label: {
            AppleSurfaceCard(
                accentBorder: activeHosts.isEmpty ? nil : .green,
                accentGlow: activeHosts.isEmpty ? .blue : .green,
                interactive: true,
                cornerRadius: 24,
                padding: EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
            ) {
                HStack(spacing: 18) {
                    DualRingQuotaGauge(
                        geminiPercent: gSnap.effectivePercent,
                        claudePercent: cSnap.effectivePercent,
                        size: 86
                    )

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            AccountMonogramView(
                                email: active?.email ?? "A",
                                tier: active?.tier ?? .free,
                                restricted: active?.isRestricted ?? false,
                                size: 36
                            )

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(active?.email ?? "尚未绑定活跃账号")
                                        .font(.headline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)

                                    if let acc = active {
                                        SemanticCapsuleBadge(
                                            text: acc.tier.rawValue,
                                            color: AppleTokens.tierColor(for: acc.tier)
                                        )
                                    }
                                    if !activeHosts.isEmpty {
                                        HStack(spacing: 3) {
                                            ForEach(activeHosts) { h in
                                                HostAppIconView(host: h, size: 15, showShadow: false)
                                            }
                                            Text(activeHosts.map(\.displayName).joined(separator: "·"))
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(.green)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.green.opacity(0.14), in: Capsule())
                                    }
                                }

                                if let acc = active {
                                    Text("当前活跃账号 · 优先级 P\(acc.priority) · 上次同步 \(AppFormatters.relativeDate(timestamp: acc.quota?.lastUpdated ?? 0))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("点击此处或工具栏「+」，通过 Google OAuth 或 Refresh Token 添加首个账号")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer(minLength: 6)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }

                        HStack(spacing: 12) {
                            DualWindowQuotaView(
                                pool: .gemini,
                                poolName: "Gemini",
                                tint: AppleTokens.geminiTint,
                                snapshot: gSnap,
                                compact: false
                            )

                            DualWindowQuotaView(
                                pool: .claude,
                                poolName: "Claude",
                                tint: AppleTokens.claudeTint,
                                snapshot: cSnap,
                                compact: false
                            )
                        }
                    }
                }
            }
        }
        .buttonStyle(TactileCardButtonStyle())
    }

    // MARK: - Smart Pick Card

    private var smartPickCard: some View {
        let rec = store.recommendation

        return AppleSurfaceCard(accentGlow: .indigo, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 12) {
                    IconSquircleTile(symbol: "bolt.fill", tint: .indigo, size: 38)
                        .symbolEffect(.bounce, value: smartSwitchBounceTrigger)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(rec.map { "推荐切换：\($0.account.email)" } ?? "Smart Pick 智能推荐")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Text(rec.map { "\($0.account.tier.rawValue) · \($0.reason)" } ?? "添加健康账号后将自动按策略推荐最佳切换目标")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)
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
                        Label("策略：\(store.config.defaultStrategy.displayName)", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(.glass)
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
                        Label("偏好：\(store.config.defaultPoolPreference.displayName)", systemImage: "cpu")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)

                    Spacer()

                    Button {
                        smartSwitchBounceTrigger += 1
                        Task { await store.smartSwitch(target: .all) }
                    } label: {
                        Label(
                            store.switchingHost == .all ? "正在热切…" : "一键智能热切",
                            systemImage: "bolt.fill"
                        )
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.blue)
                    .controlSize(.regular)
                    .disabled(rec == nil || store.switchingHost != nil)
                }
            }
        }
    }

    // MARK: - 4-Host Live Status Matrix (Real macOS App Icons)

    private var hostGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 208, maximum: 330), spacing: 14)],
            spacing: 14
        ) {
            ForEach(Array(TargetHost.individualHosts.enumerated()), id: \.element.id) { idx, host in
                HostStatusCard(
                    host: host,
                    status: store.hostStatuses.first(where: { $0.host == host })
                )
                .staggeredEntrance(index: 6 + idx)
            }
        }
    }
}

private struct DashboardKPICard<Icon: View>: View {
    let title: String
    let tint: Color
    let valueText: String
    let subtitle: String
    let progress: Double
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        AppleSurfaceCard(
            accentGlow: tint,
            interactive: true,
            cornerRadius: 22,
            padding: EdgeInsets(top: 14, leading: 15, bottom: 14, trailing: 15)
        ) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    icon()
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Text(valueText)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                CapsuleProgressBar(progress: progress, tint: tint, height: 5.5)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct HostStatusCard: View {
    @Environment(AppStore.self) private var store
    let host: TargetHost
    let status: HostActiveStatus?

    var body: some View {
        let running = status?.running == true
        let installed = status?.installed == true
        let tint = AppleTokens.hostTint(running: running, installed: installed)

        AppleSurfaceCard(
            accentBorder: running ? .green : nil,
            accentGlow: running ? .green : nil,
            interactive: true,
            cornerRadius: 20,
            padding: EdgeInsets(top: 14, leading: 15, bottom: 14, trailing: 15)
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    HostAppIconView(host: host, size: 38, showShadow: true)
                        .opacity(installed ? 1.0 : 0.50)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(host.displayName)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        HStack(spacing: 4) {
                            LivePulseDot(color: tint, pulsing: running, size: 6)
                            Text(running ? "运行中" : (installed ? "已安装" : "未检测"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(running ? .green : .secondary)
                        }
                    }

                    Spacer(minLength: 4)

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
                            let g7 = gs.weeklyPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                            let c5 = cs.fiveHourPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                            let c7 = cs.weeklyPercent.map { "\(Int($0.rounded()))%" } ?? "—"
                            Button {
                                Task { await store.switchAccount(id: acc.id, target: host) }
                            } label: {
                                Text("\(acc.email)  (\(acc.tier.rawValue) · G \(g5)/\(g7) · C \(c5)/\(c7))")
                            }
                        }
                    } label: {
                        Label("切号", systemImage: "bolt.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                    .disabled(store.accounts.isEmpty || store.switchingHost != nil)
                }

                Text(status?.activeEmail ?? "未绑定账号")
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}
