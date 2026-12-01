import AntigravityCore
import SwiftUI

/// Authentic Apple macOS 26 Control Center Popover:
/// Built directly on the host NSPopover's native Liquid Glass vibrancy using subtle translucent group surfaces,
/// native segmented Picker, system accentColor prominent actions, and Control Center menu footer rows.
struct MenuBarPopoverView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case quickSwitch = "切号"
        case telemetry = "遥测"

        var id: String { rawValue }
    }

    @Environment(AppStore.self) private var store
    let onOpenMain: () -> Void
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    @State private var mode: Mode = .quickSwitch
    @State private var selectedTargetHost: TargetHost = .all

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerRow

            Picker("", selection: $mode) {
                ForEach(Mode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                if mode == .quickSwitch {
                    quickSwitchContent
                } else {
                    telemetryContent
                }
            }
            .animation(.easeOut(duration: 0.14), value: mode)

            Divider()
                .opacity(0.65)

            footerSection
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 10)
        .frame(width: 344)
        .preferredColorScheme(store.preferredColorScheme)
    }

    // MARK: - Control Center Header

    private var headerRow: some View {
        HStack(spacing: 9) {
            BrandMarkIcon(size: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text("Antigravity")
                    .font(.headline)
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer()

            Button {
                Task { await store.refreshAllQuotas() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: store.isRefreshingAll)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.isRefreshingAll)
            .help("刷新全部配额与今日遥测")

            Button(action: onOpenMain) {
                Image(systemName: "macwindow")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("打开主窗口")
        }
    }

    private var headerSubtitle: String {
        if let switching = store.switchingHost { return "正在热切 \(switching.displayName)…" }
        if store.isRefreshingAll { return "正在同步配额…" }
        if store.accounts.isEmpty { return "尚未添加账号" }
        return "\(store.healthyAccountCount)/\(store.accounts.count) 可用 · \(store.runningHostsCount) 宿主运行"
    }

    // MARK: - Quick Switch Page

    private var quickSwitchContent: some View {
        let active = store.primaryActiveAccount
        let empty = DualPoolWindowSnapshot()
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? empty

        return VStack(alignment: .leading, spacing: 10) {
            // Active Account Vibrancy Module
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    StatusDot(
                        color: active != nil ? AppleTokens.healthy : Color.secondary.opacity(0.4),
                        size: 7
                    )
                    Text(active?.email ?? "尚未绑定账号")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if let active {
                        TierPillBadge(tier: active.tier)
                    }
                }

                if store.isSplitHostBound {
                    Text("当前处于多宿主分绑状态（下方可按单宿主切换）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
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
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            // Native Target Host Pill Strip
            HStack(spacing: 4) {
                ForEach([TargetHost.all, .app, .ide, .plugin, .agy]) { host in
                    let isSelected = selectedTargetHost == host
                    let status = store.hostStatus(for: host)
                    let installed = host == .all || status?.installed == true
                    let running = status?.running == true

                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            selectedTargetHost = host
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            HostAppIconView(host: host, size: 13.5, showShadow: false)
                                .opacity(installed ? 1.0 : 0.4)
                            Text(host.displayName)
                                .font(.caption2.weight(isSelected ? .semibold : .medium))
                            if running && !isSelected {
                                StatusDot(color: AppleTokens.healthy, size: 4.5)
                            }
                        }
                        .foregroundStyle(isSelected ? Color.white : (installed ? Color.primary : Color.secondary))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.055))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!installed)
                }
            }

            // Native Apple Accent Prominent Smart Switch CTA
            Button {
                Task { await store.smartSwitch(target: selectedTargetHost) }
            } label: {
                Label(
                    store.switchingHost != nil
                        ? "正在热切…"
                        : "智能热切 · \(selectedTargetHost.fullTitle)",
                    systemImage: "bolt.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(store.recommendation == nil || store.switchingHost != nil)

            // Control Center Wi-Fi-Style Account List
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("可用账号")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("点击即切 · 5h / 7d")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 2)

                let healthy = store.healthyAccountsSorted
                if healthy.isEmpty {
                    Text("暂无可用账号，打开主窗口点击「+」添加")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 16)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(healthy) { acc in
                                let isBoundForTarget: Bool = {
                                    if selectedTargetHost == .all {
                                        return !store.isSplitHostBound && acc.id == active?.id
                                    }
                                    return store.account(forHost: selectedTargetHost)?.id == acc.id
                                }()

                                ControlCenterAccountRow(
                                    account: acc,
                                    isActive: isBoundForTarget,
                                    onSelect: {
                                        Task { await store.switchAccount(id: acc.id, target: selectedTargetHost) }
                                    }
                                )
                            }
                        }
                    }
                    .frame(height: min(176, max(54, CGFloat(healthy.count) * 44)))
                }
            }
        }
    }

    // MARK: - Telemetry Page

    private var telemetryContent: some View {
        let t = store.todayTelemetry

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                miniStat(label: "今日 Token", value: AppFormatters.compactCount(t.totalTokens))
                Divider().frame(height: 28)
                miniStat(label: "缓存命中", value: String(format: "%.1f%%", t.cacheHitRate))
                Divider().frame(height: 28)
                miniStat(label: "速率", value: String(format: "%.0f tok/s", t.avgTps))
            }
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text("24 小时用量")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Mini24hSparkbarView(buckets: t.hourlyBuckets, barHeight: 58)
            }
            .padding(11)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text("主力模型")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if t.models.isEmpty {
                    Text("今日暂无模型调用记录")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    let maxM = max(1, t.models.first?.totalTokens ?? 1)
                    ForEach(t.models.prefix(3)) { m in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(m.model)
                                    .font(.caption.monospaced())
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(AppFormatters.compactCount(m.totalTokens))
                                    .font(.caption.weight(.semibold))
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
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    private func miniStat(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Apple Control Center Footer Rows

    private var footerSection: some View {
        VStack(spacing: 1) {
            ControlCenterFooterRow(title: "打开 Antigravity Manager…", shortcut: nil, action: onOpenMain)
            HStack(spacing: 6) {
                ControlCenterFooterRow(title: "设置…", shortcut: "⌘,", action: onOpenSettings)
                ControlCenterFooterRow(title: "退出", shortcut: "⌘Q", destructive: false, action: onQuit)
                    .frame(width: 96)
            }
        }
    }
}

private struct ControlCenterAccountRow: View {
    let account: Account
    let isActive: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        let gs = account.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cs = account.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        Button(action: onSelect) {
            HStack(spacing: 9) {
                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary.opacity(0.45))

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(account.email)
                            .font(.callout.weight(isActive ? .semibold : .regular))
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
                    .font(.caption2.monospaced())
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.08) : (isActive ? Color.accentColor.opacity(0.08) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private func fmt(_ val: Double?) -> String {
        val.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}

private struct ControlCenterFooterRow: View {
    let title: String
    let shortcut: String?
    var destructive: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.callout)
                    .foregroundStyle(destructive ? Color.red : Color.primary)
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
