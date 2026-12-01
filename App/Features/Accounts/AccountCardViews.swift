import AntigravityCore
import SwiftUI

// MARK: - Redesigned iOS 26 Bento Account Card (Compact Dual-Ring + Unified Side-by-Side Dual-Pool Well)

struct AccountGridCardView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    let account: Account
    let activeHosts: [TargetHost]
    let onOpenDetail: () -> Void

    private var isRefreshing: Bool {
        store.refreshingAccountIds.contains(account.id)
    }

    var body: some View {
        let empty = DualPoolWindowSnapshot()
        let gSnap = account.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = account.quota?.dualPoolSnapshot(for: .claude) ?? empty
        let isActive = !activeHosts.isEmpty
        let accent: Color? = account.isRestricted ? .red : (isActive ? .green : nil)

        AppleSurfaceCard(
            accentBorder: accent,
            accentGlow: accent,
            interactive: true,
            cornerRadius: 22,
            padding: EdgeInsets(top: 14, leading: 15, bottom: 13, trailing: 15)
        ) {
            VStack(alignment: .leading, spacing: 11) {
                // 1. Hero Strip: Identity + Tier + Glanceable Dual-Ring Health Gauge
                HStack(spacing: 10) {
                    AccountMonogramView(
                        email: account.email,
                        tier: account.tier,
                        restricted: account.isRestricted,
                        size: 38,
                        isActive: isActive
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(account.displayTitle)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(account.displayTitle == account.email ? .middle : .tail)

                            SemanticCapsuleBadge(
                                text: account.tier.rawValue,
                                color: AppleTokens.tierColor(for: account.tier)
                            )

                            if account.priority != 50 {
                                Text("P\(account.priority)")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }

                        if account.displayTitle != account.email {
                            Text(account.email)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0)) · 优先级 P\(account.priority)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    DualRingQuotaGauge(
                        geminiPercent: gSnap.effectivePercent,
                        claudePercent: cSnap.effectivePercent,
                        size: 46,
                        showSubtitle: false
                    )
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpenDetail)

                // 2. Unified Concentric Two-Column Quota Well (Gemini | Claude Side-by-Side)
                UnifiedDualPoolWell(gemini: gSnap, claude: cSnap, colorScheme: colorScheme)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onOpenDetail)

                // 3. Status / Tags & Quick Action Footer
                HStack(spacing: 6) {
                    footerStatusView

                    Spacer(minLength: 4)

                    Button {
                        Task { await store.refreshQuota(accountId: account.id) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .symbolEffect(.rotate, isActive: isRefreshing)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                    .disabled(isRefreshing)
                    .help("刷新该账号配额")

                    AccountSwitchMenuButton(account: account, labelTitle: "切号")
                }
            }
        }
        .contextMenu {
            AccountContextMenuItems(account: account, onOpenDetail: onOpenDetail)
        }
    }

    @ViewBuilder
    private var footerStatusView: some View {
        if let reason = account.restrictionReason {
            HStack(spacing: 4) {
                Image(systemName: account.banned ? "exclamationmark.shield.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                Text(account.banned ? "已封禁" : reason)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.red)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Color.red.opacity(0.12), in: Capsule())
        } else if !activeHosts.isEmpty {
            HStack(spacing: 4) {
                ForEach(activeHosts) { h in
                    HostAppIconView(host: h, size: 15, showShadow: false)
                }
                Text(activeHosts.map(\.displayName).joined(separator: "·"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.green)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Color.green.opacity(0.13), in: Capsule())
        } else if !account.tags.isEmpty {
            HStack(spacing: 4) {
                ForEach(account.tags.prefix(2), id: \.self) { tag in
                    Text("#\(tag)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.055), in: Capsule())
                }
            }
        } else {
            Text("同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0))")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }
}

private struct UnifiedDualPoolWell: View {
    let gemini: DualPoolWindowSnapshot
    let claude: DualPoolWindowSnapshot
    let colorScheme: ColorScheme

    var body: some View {
        let shape = ConcentricRectangle(corners: .concentric(minimum: 14), isUniform: true)

        HStack(spacing: 0) {
            poolColumn(
                pool: .gemini,
                title: "Gemini",
                tint: AppleTokens.geminiTint,
                snapshot: gemini
            )

            Rectangle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07))
                .frame(width: 0.75)
                .padding(.vertical, 10)

            poolColumn(
                pool: .claude,
                title: "Claude",
                tint: AppleTokens.claudeTint,
                snapshot: claude
            )
        }
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.032),
            in: shape
        )
        .overlay(
            shape.stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06), lineWidth: 0.6)
        )
    }

    private func poolColumn(
        pool: ModelPoolIconView.Pool,
        title: String,
        tint: Color,
        snapshot: DualPoolWindowSnapshot
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                ModelPoolIconView(pool: pool, size: 16)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 2)
                if let eff = snapshot.effectivePercent {
                    Text("\(Int(eff.rounded()))%")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AppleTokens.quotaColor(for: eff))
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Text("—")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
            }

            compactWindowLine(tag: "5h", percent: snapshot.fiveHourPercent, resetISO: snapshot.fiveHourResetTime, fallbackTint: tint)
            compactWindowLine(tag: "7d", percent: snapshot.weeklyPercent, resetISO: snapshot.weeklyResetTime, fallbackTint: tint)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9.5)
        .frame(maxWidth: .infinity)
    }

    private func compactWindowLine(tag: String, percent: Double?, resetISO: String?, fallbackTint: Color) -> some View {
        let color = percent.map { AppleTokens.quotaColor(for: $0) }
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(tag)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(color ?? .secondary)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 2)
                if let cd = AppFormatters.countdown(fromISO: resetISO) {
                    Text(cd)
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Text(percent.map { "\(Int($0.rounded()))%" } ?? "—")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color ?? .secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            CapsuleProgressBar(
                progress: (percent ?? 0) / 100.0,
                tint: color ?? fallbackTint.opacity(0.32),
                height: 4.5
            )
        }
    }
}

// MARK: - Redesigned High-Density Account List Row

struct AccountListRowView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    let account: Account
    let activeHosts: [TargetHost]
    let onOpenDetail: () -> Void

    private var isRefreshing: Bool {
        store.refreshingAccountIds.contains(account.id)
    }

    var body: some View {
        let empty = DualPoolWindowSnapshot()
        let gSnap = account.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = account.quota?.dualPoolSnapshot(for: .claude) ?? empty
        let isActive = !activeHosts.isEmpty
        let accent: Color? = account.isRestricted ? .red : (isActive ? .green : nil)

        AppleSurfaceCard(
            accentBorder: accent,
            accentGlow: accent,
            interactive: true,
            cornerRadius: 18,
            padding: EdgeInsets(top: 11, leading: 15, bottom: 11, trailing: 14)
        ) {
            HStack(spacing: 14) {
                AccountMonogramView(
                    email: account.email,
                    tier: account.tier,
                    restricted: account.isRestricted,
                    size: 34,
                    isActive: isActive
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(account.email)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        SemanticCapsuleBadge(
                            text: account.tier.rawValue,
                            color: AppleTokens.tierColor(for: account.tier)
                        )
                        if account.isRestricted {
                            SemanticCapsuleBadge(text: account.banned ? "封禁" : "受限", color: .red)
                        } else if isActive {
                            HStack(spacing: 3) {
                                ForEach(activeHosts) { h in
                                    HostAppIconView(host: h, size: 14, showShadow: false)
                                }
                                Text(activeHosts.map(\.displayName).joined(separator: "·"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.green)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.green.opacity(0.13), in: Capsule())
                        }
                    }

                    if let reason = account.restrictionReason {
                        Text(reason)
                            .font(.caption2)
                            .foregroundStyle(.red)
                            .lineLimit(1)
                    } else {
                        let tagsPart = account.tags.isEmpty ? "" : " · " + account.tags.map { "#\($0)" }.joined(separator: " ")
                        Text("P\(account.priority) · 同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0))\(tagsPart)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)

                // Compact inline pool strips
                HStack(spacing: 12) {
                    inlinePoolStrip(pool: .gemini, snapshot: gSnap, tint: AppleTokens.geminiTint)
                    inlinePoolStrip(pool: .claude, snapshot: cSnap, tint: AppleTokens.claudeTint)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.032),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                )

                HStack(spacing: 6) {
                    Button {
                        Task { await store.refreshQuota(accountId: account.id) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .symbolEffect(.rotate, isActive: isRefreshing)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                    .disabled(isRefreshing)

                    AccountSwitchMenuButton(account: account, labelTitle: "切号")

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpenDetail)
        .contextMenu {
            AccountContextMenuItems(account: account, onOpenDetail: onOpenDetail)
        }
    }

    private func inlinePoolStrip(
        pool: ModelPoolIconView.Pool,
        snapshot: DualPoolWindowSnapshot,
        tint: Color
    ) -> some View {
        let eff = snapshot.effectivePercent
        let color = eff.map { AppleTokens.quotaColor(for: $0) } ?? tint.opacity(0.35)

        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 5) {
                ModelPoolIconView(pool: pool, size: 14)
                Text("5h \(fmt(snapshot.fiveHourPercent))")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text("7d \(fmt(snapshot.weeklyPercent))")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            CapsuleProgressBar(progress: (eff ?? 0) / 100.0, tint: color, height: 4)
        }
        .frame(width: 132)
    }

    private func fmt(_ val: Double?) -> String {
        val.map { "\(Int($0.rounded()))%" } ?? "—"
    }
}

struct AccountSwitchMenuButton: View {
    @Environment(AppStore.self) private var store
    let account: Account
    let labelTitle: String

    var body: some View {
        Menu {
            ForEach(TargetHost.allCases) { host in
                Button {
                    Task { await store.switchAccount(id: account.id, target: host) }
                } label: {
                    Label(host.fullTitle, systemImage: host.symbolName)
                }
            }
        } label: {
            Label(labelTitle, systemImage: "bolt.fill")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.glass)
        .controlSize(.mini)
        .disabled(store.switchingHost != nil)
    }
}

struct AccountContextMenuItems: View {
    @Environment(AppStore.self) private var store
    let account: Account
    let onOpenDetail: () -> Void

    var body: some View {
        Button {
            onOpenDetail()
        } label: {
            Label("查看详情与指纹", systemImage: "info.circle")
        }

        Menu("切换至宿主") {
            ForEach(TargetHost.allCases) { host in
                Button {
                    Task { await store.switchAccount(id: account.id, target: host) }
                } label: {
                    Label(host.fullTitle, systemImage: host.symbolName)
                }
            }
        }

        Button {
            Task { await store.refreshQuota(accountId: account.id) }
        } label: {
            Label("刷新配额", systemImage: "arrow.clockwise")
        }

        Button {
            Task { await store.probeBan(accountId: account.id) }
        } label: {
            Label("运行封禁探针", systemImage: "shield.lefthalf.filled")
        }

        Divider()

        Button {
            Task { await store.setAccountDisabled(id: account.id, disabled: !account.disabled) }
        } label: {
            Label(account.disabled ? "启用账号" : "禁用账号", systemImage: account.disabled ? "checkmark.circle" : "pause.circle")
        }

        Button(role: .destructive) {
            Task { await store.deleteAccounts(ids: [account.id]) }
        } label: {
            Label("删除账号", systemImage: "trash")
        }
    }
}
