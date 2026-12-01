import AntigravityCore
import SwiftUI

/// iOS 26 / macOS 26 Control Center Liquid Glass 菜单栏控制中心，与主窗口共享 `AppStore`、真实图标与核心组件。
struct MenuBarPopoverView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case quickSwitch = "一键切号"
        case telemetry = "今日遥测"

        var id: String { rawValue }
    }

    @Environment(AppStore.self) private var store
    let onOpenMain: () -> Void
    let onQuit: () -> Void

    @State private var mode: Mode = .quickSwitch
    @State private var selectedTargetHost: TargetHost = .all
    @Namespace private var hostChipNS

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(alignment: .leading, spacing: 11) {
                headerRow

                LiquidGlassSegmentedControl(
                    options: Mode.allCases,
                    selection: $mode,
                    title: \.rawValue,
                    compact: true
                )

                Group {
                    if mode == .quickSwitch {
                        quickSwitchContent
                    } else {
                        telemetryContent
                    }
                }
                .id(mode)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.16), value: mode)

                Divider()
                    .opacity(0.55)

                footerRow
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
        }
        .frame(width: 400)
        .preferredColorScheme(store.preferredColorScheme)
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 10) {
            BrandMarkIcon(size: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text("Antigravity")
                    .font(.system(size: 14, weight: .bold))
                Text(headerSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await store.refreshAllQuotas() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .symbolEffect(.rotate, isActive: store.isRefreshingAll)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.glass)
            .clipShape(Circle())
            .disabled(store.isRefreshingAll)
            .help("刷新配额与今日遥测")

            Button(action: onOpenMain) {
                Image(systemName: "macwindow")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.glass)
            .clipShape(Circle())
            .help("打开主窗口")
        }
    }

    private var headerSubtitle: String {
        if store.isRefreshingAll { return "正在同步配额…" }
        if store.accounts.isEmpty { return "独立存储 · 待添加账号" }
        return "账号池 \(store.healthyAccountCount)/\(store.accounts.count) 可用"
    }

    // MARK: - Quick Switch Page

    private var quickSwitchContent: some View {
        let active = store.primaryActiveAccount
        let empty = DualPoolWindowSnapshot()
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? empty

        return VStack(alignment: .leading, spacing: 10) {
            // Active Hero Liquid Glass Card with Dual-Ring Gauge
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    DualRingQuotaGauge(
                        geminiPercent: gSnap.effectivePercent,
                        claudePercent: cSnap.effectivePercent,
                        size: 46,
                        showSubtitle: false
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(active?.email ?? "尚未绑定账号")
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            SemanticCapsuleBadge(
                                text: active?.tier.rawValue ?? "FREE",
                                color: AppleTokens.tierColor(for: active?.tier ?? .free)
                            )
                        }
                        Text("实时双池配额与重置倒计时")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }

                DualWindowQuotaView(
                    pool: .gemini,
                    poolName: "Gemini",
                    tint: AppleTokens.geminiTint,
                    snapshot: gSnap,
                    compact: true
                )

                DualWindowQuotaView(
                    pool: .claude,
                    poolName: "Claude",
                    tint: AppleTokens.claudeTint,
                    snapshot: cSnap,
                    compact: true
                )
            }
            .padding(12)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .containerShape(.rect(cornerRadius: 18, style: .continuous))

            // Real App-Icon Target Host Chips
            HStack(spacing: 5) {
                ForEach([TargetHost.all, .app, .ide, .plugin, .agy]) { host in
                    let isSelected = selectedTargetHost == host
                    let status = store.hostStatuses.first(where: { $0.host == host })
                    let running = status?.running == true

                    Button {
                        withAnimation(.spring(duration: 0.28, bounce: 0.20)) {
                            selectedTargetHost = host
                        }
                    } label: {
                        HStack(spacing: 4) {
                            HostAppIconView(host: host, size: 15, showShadow: false)
                            Text(host.displayName)
                                .font(.system(size: 11, weight: .semibold))
                            if running && !isSelected {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 4.5, height: 4.5)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                    }
                    .buttonStyle(TactileCardButtonStyle())
                    .glassEffect(
                        isSelected ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                        in: .capsule
                    )
                    .glassEffectID(host.rawValue, in: hostChipNS)
                    .glassEffectTransition(.matchedGeometry)
                }
            }

            // Prominent Smart Switch Action
            Button {
                Task { await store.smartSwitch(target: selectedTargetHost) }
            } label: {
                Label("一键智能热切 · \(selectedTargetHost.fullTitle)", systemImage: "bolt.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.glassProminent)
            .tint(.blue)
            .controlSize(.large)
            .disabled(store.recommendation == nil || store.switchingHost != nil)

            Text("点击任意账号一键热切（含 5h / 7d 余量）")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            ScrollView {
                LazyVStack(spacing: 5) {
                    let healthy = store.healthyAccountsSorted
                    if healthy.isEmpty {
                        Text("暂无可用账号，请在主窗口点击「+」添加")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 22)
                    } else {
                        ForEach(healthy) { acc in
                            MenuBarAccountRow(
                                account: acc,
                                isActive: acc.id == active?.id,
                                onSelect: {
                                    Task { await store.switchAccount(id: acc.id, target: selectedTargetHost) }
                                }
                            )
                        }
                    }
                }
            }
            .frame(height: 152)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
        }
    }

    // MARK: - Telemetry Page

    private var telemetryContent: some View {
        let t = store.todayTelemetry

        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                miniKPITile(title: "今日总 Token", symbol: "sum", tint: .blue, value: AppFormatters.compactCount(t.totalTokens))
                miniKPITile(title: "缓存命中率", symbol: "bolt.shield.fill", tint: .green, value: String(format: "%.1f%%", t.cacheHitRate))
                miniKPITile(title: "平均速率", symbol: "speedometer", tint: .orange, value: String(format: "%.1f tok/s", t.avgTps))
                miniKPITile(title: "会话轮次", symbol: "bubble.left.fill", tint: .purple, value: "\(t.totalTurns) 轮")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("今日 24 小时 Token 节奏")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Mini24hSparkbarView(buckets: t.hourlyBuckets, barHeight: 68)
            }
            .padding(12)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text("今日主力模型")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                if t.models.isEmpty {
                    Text("今日暂无模型调用记录")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 8)
                } else {
                    let maxM = max(1, t.models.first?.totalTokens ?? 1)
                    ForEach(t.models.prefix(3)) { m in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(m.model)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(AppFormatters.compactCount(m.totalTokens))
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                            }
                            CapsuleProgressBar(progress: Double(m.totalTokens) / Double(maxM), tint: .blue, height: 4.5)
                        }
                    }
                }
            }
            .padding(12)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func miniKPITile(title: String, symbol: String, tint: Color, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Footer

    private var footerRow: some View {
        HStack {
            Button("打开主窗口", action: onOpenMain)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()

            Text("右键图标极速切号")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)

            Spacer()

            Button("退出", action: onQuit)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

private struct MenuBarAccountRow: View {
    let account: Account
    let isActive: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        let gs = account.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cs = account.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        Button(action: onSelect) {
            HStack(spacing: 8) {
                Circle()
                    .fill(isActive ? Color.green : Color.secondary.opacity(0.35))
                    .frame(width: 6.5, height: 6.5)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(account.email)
                            .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        SemanticCapsuleBadge(text: account.tier.rawValue, color: AppleTokens.tierColor(for: account.tier))
                    }
                    HStack(spacing: 10) {
                        Text("G \(fmt(gs.fiveHourPercent))/\(fmt(gs.weeklyPercent))")
                            .foregroundStyle(.blue)
                        Text("C \(fmt(cs.fiveHourPercent))/\(fmt(cs.weeklyPercent))")
                            .foregroundStyle(AppleTokens.claudeTint)
                    }
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                }

                Spacer(minLength: 4)

                Image(systemName: isActive ? "checkmark.circle.fill" : "bolt.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isActive ? Color.green : Color.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.09) : (isActive ? Color.green.opacity(0.11) : Color.primary.opacity(0.04)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isActive ? Color.green.opacity(0.36) : Color.clear, lineWidth: 0.75)
            )
        }
        .buttonStyle(TactileCardButtonStyle())
        .onHover { isHovered = $0 }
    }

    private func fmt(_ val: Double?) -> String {
        val.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}
