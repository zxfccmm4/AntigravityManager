import AntigravityCore
import SwiftUI

/// Precision macOS 26 Menu Bar Popover:
/// The host NSPopover provides authentic Liquid Glass chrome; interior sections use crisp 1px hairlines with ZERO nested glass blur.
struct MenuBarPopoverView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case quickSwitch = "一键切号"
        case telemetry = "今日遥测"

        var id: String { rawValue }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    let onOpenMain: () -> Void
    let onQuit: () -> Void

    @State private var mode: Mode = .quickSwitch
    @State private var selectedTargetHost: TargetHost = .all

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow

            PrecisionSegmentedControl(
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
            .animation(.easeOut(duration: 0.14), value: mode)

            HairlineDivider()

            footerRow
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(width: 380)
        .preferredColorScheme(store.preferredColorScheme)
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 9) {
            BrandMarkIcon(size: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text("Antigravity")
                    .font(.system(size: 13.5, weight: .semibold))
                Text(headerSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await store.refreshAllQuotas() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .symbolEffect(.rotate, isActive: store.isRefreshingAll)
                    .frame(width: 26, height: 26)
                    .background(
                        AppleTokens.elevatedSurface(colorScheme).opacity(0.8),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(store.isRefreshingAll)
            .help("刷新配额与今日遥测")

            Button(action: onOpenMain) {
                Image(systemName: "macwindow")
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 26, height: 26)
                    .background(
                        AppleTokens.elevatedSurface(colorScheme).opacity(0.8),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .help("打开主窗口")
        }
    }

    private var headerSubtitle: String {
        if store.isRefreshingAll { return "正在同步配额…" }
        if store.accounts.isEmpty { return "独立存储 · 待添加账号" }
        return "账号池 \(store.healthyAccountCount)/\(store.accounts.count) 可用"
    }

    // MARK: - Quick Switch Content

    private var quickSwitchContent: some View {
        let active = store.primaryActiveAccount
        let empty = DualPoolWindowSnapshot()
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? empty

        return VStack(alignment: .leading, spacing: 10) {
            // Active Account Summary (Zero nested glass)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    StatusDot(
                        color: active != nil ? AppleTokens.healthy : Color.secondary.opacity(0.35),
                        size: 6.5
                    )
                    Text(active?.email ?? "尚未绑定账号")
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if let active {
                        TierPillBadge(tier: active.tier)
                    }
                }

                DualTrackPoolView(
                    pool: .gemini,
                    poolName: "Gemini",
                    tint: AppleTokens.geminiTint,
                    snapshot: gSnap,
                    compact: true
                )

                DualTrackPoolView(
                    pool: .claude,
                    poolName: "Claude",
                    tint: AppleTokens.claudeTint,
                    snapshot: cSnap,
                    compact: true
                )
            }
            .padding(11)
            .background(
                AppleTokens.surfaceBackground(colorScheme).opacity(0.75),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
            )

            // Target Host Chips
            HStack(spacing: 4) {
                ForEach([TargetHost.all, .app, .ide, .plugin, .agy]) { host in
                    let isSelected = selectedTargetHost == host
                    let running = store.hostStatus(for: host)?.running == true

                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            selectedTargetHost = host
                        }
                    } label: {
                        HStack(spacing: 4) {
                            HostAppIconView(host: host, size: 14, showShadow: false)
                            Text(host.displayName)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            if running && !isSelected {
                                StatusDot(color: AppleTokens.healthy, size: 4.5)
                            }
                        }
                        .foregroundStyle(isSelected ? AppleTokens.primaryActionText(colorScheme) : Color.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? AppleTokens.primaryActionFill(colorScheme) : AppleTokens.elevatedSurface(colorScheme).opacity(0.75))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Primary Matte Smart Switch CTA
            Button {
                Task { await store.smartSwitch(target: selectedTargetHost) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11))
                    Text("一键智能热切 · \(selectedTargetHost.fullTitle)")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(MattePrimaryButtonStyle())
            .disabled(store.recommendation == nil || store.switchingHost != nil)

            Text("点击账号即可热切（5h / 7d）")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            ScrollView {
                LazyVStack(spacing: 0) {
                    let healthy = store.healthyAccountsSorted
                    if healthy.isEmpty {
                        Text("暂无可用账号，请在主窗口点击「+」添加")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 20)
                    } else {
                        ForEach(Array(healthy.enumerated()), id: \.element.id) { idx, acc in
                            if idx > 0 { HairlineDivider().padding(.leading, 24) }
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
                .background(
                    AppleTokens.surfaceBackground(colorScheme).opacity(0.72),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
                )
            }
            .frame(height: 152)
        }
    }

    // MARK: - Telemetry Content

    private var telemetryContent: some View {
        let t = store.todayTelemetry

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                miniStat(label: "今日 Token", value: AppFormatters.compactCount(t.totalTokens))
                HairlineDivider(vertical: true).frame(height: 30)
                miniStat(label: "缓存命中", value: String(format: "%.1f%%", t.cacheHitRate))
                HairlineDivider(vertical: true).frame(height: 30)
                miniStat(label: "平均速率", value: String(format: "%.0f tok/s", t.avgTps))
            }
            .padding(.vertical, 10)
            .background(
                AppleTokens.surfaceBackground(colorScheme).opacity(0.75),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("今日 24 小时用量")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Mini24hSparkbarView(buckets: t.hourlyBuckets, barHeight: 62)
            }
            .padding(11)
            .background(
                AppleTokens.surfaceBackground(colorScheme).opacity(0.75),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("主力模型")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                if t.models.isEmpty {
                    Text("今日暂无模型调用记录")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 6)
                } else {
                    let maxM = max(1, t.models.first?.totalTokens ?? 1)
                    ForEach(t.models.prefix(3)) { m in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(m.model)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(AppFormatters.compactCount(m.totalTokens))
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                            }
                            PrecisionProgressBar(
                                progress: Double(m.totalTokens) / Double(maxM),
                                tint: m.model.lowercased().contains("claude") ? AppleTokens.claudeTint : AppleTokens.geminiTint,
                                height: 3.5
                            )
                        }
                    }
                }
            }
            .padding(11)
            .background(
                AppleTokens.surfaceBackground(colorScheme).opacity(0.75),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
            )
        }
    }

    private func miniStat(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Footer

    private var footerRow: some View {
        HStack {
            Button("打开主窗口", action: onOpenMain)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)

            Spacer()

            Text("右键图标极速切号")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)

            Spacer()

            Button("退出", action: onQuit)
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }
}

private struct MenuBarAccountRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let account: Account
    let isActive: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        let gs = account.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cs = account.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        Button(action: onSelect) {
            HStack(spacing: 8) {
                StatusDot(
                    color: isActive ? AppleTokens.healthy : Color.secondary.opacity(0.25),
                    size: 6
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(account.email)
                            .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        TierPillBadge(tier: account.tier)
                    }
                    HStack(spacing: 9) {
                        Text("G \(fmt(gs.fiveHourPercent))/\(fmt(gs.weeklyPercent))")
                            .foregroundStyle(AppleTokens.geminiTint)
                        Text("C \(fmt(cs.fiveHourPercent))/\(fmt(cs.weeklyPercent))")
                            .foregroundStyle(AppleTokens.claudeTint)
                    }
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                }

                Spacer(minLength: 4)

                Image(systemName: isActive ? "checkmark" : "bolt.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActive ? AppleTokens.healthy : Color.secondary.opacity(0.6))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isHovered ? AppleTokens.hoverSurface(colorScheme) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private func fmt(_ val: Double?) -> String {
        val.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}
