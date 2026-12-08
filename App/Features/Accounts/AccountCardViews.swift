import AntigravityCore
import AppKit
import SwiftUI

// MARK: - Inline 4-Host Relay Switcher (Signature Direct-Manipulation Moment)

struct InlineHostRelayStrip: View {
    @Environment(AppStore.self) private var store

    let account: Account
    let activeHosts: [TargetHost]

    @State private var hoveredHost: TargetHost?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(TargetHost.individualHosts) { host in
                let status = store.hostStatus(for: host)
                let installed = status?.installed == true
                let isBound = activeHosts.contains(host)
                let isDisabled = !installed || account.isRestricted || store.switchingHost != nil
                let isHovered = hoveredHost == host && !isDisabled

                Button {
                    guard !isDisabled else { return }
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    Task { await store.switchAccount(id: account.id, target: host) }
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        HostAppIconView(host: host, size: 17, showShadow: false)
                            .opacity(iconOpacity(installed: installed, isBound: isBound, isHovered: isHovered))

                        if isBound && !account.isRestricted {
                            Circle()
                                .fill(AppleTokens.healthy)
                                .frame(width: 5.5, height: 5.5)
                                .overlay(
                                    Circle()
                                        .strokeBorder(AppleTokens.surfaceBackground, lineWidth: 1)
                                )
                                .offset(x: 2, y: 2)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                isBound
                                    ? AppleTokens.elevatedSurface
                                    : (isHovered ? AppleTokens.hoverSurface : Color.clear)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(
                                isBound
                                    ? AppleTokens.healthy.opacity(0.45)
                                    : (isHovered ? AppleTokens.hairline : Color.clear),
                                lineWidth: 0.75
                            )
                    )
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
                .onHover { hovering in
                    hoveredHost = hovering ? host : (hoveredHost == host ? nil : hoveredHost)
                }
                .help(tooltipText(host: host, installed: installed, isBound: isBound))
            }
        }
    }

    private func iconOpacity(installed: Bool, isBound: Bool, isHovered: Bool) -> Double {
        if account.isRestricted { return 0.16 }
        if !installed { return 0.15 }
        if isBound { return 1.0 }
        return isHovered ? 0.90 : 0.28
    }

    private func tooltipText(host: TargetHost, installed: Bool, isBound: Bool) -> String {
        if let reason = account.restrictionReason {
            return "账号受限（\(reason)），无法切换至 \(host.displayName)"
        }
        if !installed {
            return "未检测到 \(host.fullTitle)"
        }
        if isBound {
            return "\(host.displayName) 当前已绑定此账号（点击重新同步）"
        }
        return "点击将 \(host.displayName) 热切至此账号"
    }
}

// MARK: - High-Density Master-Detail Account Table Row (54pt Crisp Row)

struct AccountTableRowView: View {
    @Environment(AppStore.self) private var store

    let account: Account
    let activeHosts: [TargetHost]
    let isSelected: Bool
    var isFocused: Bool = false
    let narrowMode: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    private var isRefreshing: Bool {
        store.refreshingAccountIds.contains(account.id)
    }

    var body: some View {
        let empty = DualPoolWindowSnapshot()
        let gSnap = account.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = account.quota?.dualPoolSnapshot(for: .claude) ?? empty
        let isActive = !activeHosts.isEmpty

        HStack(spacing: 12) {
            HStack(spacing: 10) {
                AccountMonogramView(
                    email: account.email,
                    restricted: account.isRestricted,
                    size: 28,
                    isActive: isActive,
                    masked: store.isAccountMasked
                )

                VStack(alignment: .leading, spacing: 2) {
                    let shownTitle = store.displayTitle(for: account)
                    let shownEmail = store.displayEmail(account.email)

                    HStack(spacing: 6) {
                        Text(shownTitle)
                            .font(.callout.weight(isSelected || isActive ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(account.displayTitle == account.email ? .middle : .tail)

                        TierPillBadge(tier: account.tier)

                        if account.priority != 50 {
                            Text("P\(account.priority)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                        }

                        if let badge = account.restrictionBadgeText {
                            SemanticMicroPill(
                                text: badge,
                                color: account.validationBlocked && !account.banned ? AppleTokens.warning : AppleTokens.critical
                            )
                        }
                    }

                    if let reason = account.restrictionReason {
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle((account.validationBlocked && !account.banned ? AppleTokens.warning : AppleTokens.critical).opacity(0.9))
                            .lineLimit(1)
                    } else if account.displayTitle != account.email {
                        Text(shownEmail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        let tagSuffix = account.tags.isEmpty ? "" : " · " + account.tags.prefix(2).map { "#\($0)" }.joined(separator: " ")
                        Text("同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0))\(tagSuffix)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

            TabularDualTrackCell(
                snapshot: gSnap,
                tint: AppleTokens.geminiTint,
                narrow: narrowMode,
                displayWindow: store.config.quotaDisplayWindow
            )
            .opacity(account.isRestricted ? 0.35 : 1.0)
            .saturation(account.isRestricted ? 0.2 : 1.0)
            .frame(width: narrowMode ? 96 : 138)

            TabularDualTrackCell(
                snapshot: cSnap,
                tint: AppleTokens.claudeTint,
                narrow: narrowMode,
                displayWindow: store.config.quotaDisplayWindow
            )
            .opacity(account.isRestricted ? 0.35 : 1.0)
            .saturation(account.isRestricted ? 0.2 : 1.0)
            .frame(width: narrowMode ? 96 : 138)

            HStack(spacing: 4) {
                if account.isRestricted {
                    if let urlStr = account.banAppealUrl ?? account.validationUrl,
                       let url = URL(string: urlStr) {
                        Button(account.banned ? "申诉" : "验证") {
                            store.openURLInBrowser(url)
                        }
                        .buttonStyle(.bordered)
                        .tint(account.banned ? AppleTokens.critical : AppleTokens.warning)
                        .controlSize(.mini)
                    }

                    Button {
                        Task { await store.probeBan(accountId: account.id) }
                    } label: {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovered ? 1.0 : 0.65)
                    .help("重新运行封禁探针")
                } else {
                    InlineHostRelayStrip(account: account, activeHosts: activeHosts)
                }

                Button {
                    Task { await store.refreshQuota(accountId: account.id) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .symbolEffect(.rotate, isActive: isRefreshing)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .opacity(isHovered || isRefreshing ? 1.0 : 0.38)
                .disabled(isRefreshing)
                .help("刷新该账号配额")
            }
            .frame(width: 136, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .frame(height: 54)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            if isSelected || isFocused {
                Rectangle()
                    .fill(Color.accentColor.opacity(isSelected ? 1.0 : 0.65))
                    .frame(width: 2.5)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            AccountContextMenuItems(account: account, onOpenDetail: onSelect)
        }
    }

    private var rowBackground: Color {
        if isSelected { return AppleTokens.selectedSurface }
        if isFocused { return AppleTokens.selectedSurface.opacity(0.6) }
        if isHovered { return AppleTokens.hoverSurface }
        return Color.clear
    }
}

// MARK: - Crisp Apple Native Grid Card

struct AccountGridCardView: View {
    @Environment(AppStore.self) private var store

    let account: Account
    let activeHosts: [TargetHost]
    let isSelected: Bool
    var isFocused: Bool = false
    let onOpenDetail: () -> Void

    private var isRefreshing: Bool {
        store.refreshingAccountIds.contains(account.id)
    }

    var body: some View {
        let empty = DualPoolWindowSnapshot()
        let gSnap = account.quota?.dualPoolSnapshot(for: .gemini) ?? empty
        let cSnap = account.quota?.dualPoolSnapshot(for: .claude) ?? empty
        let isActive = !activeHosts.isEmpty

        PrecisionSurface(
            cornerRadius: 12,
            padding: EdgeInsets(top: 14, leading: 15, bottom: 12, trailing: 15),
            interactive: true,
            isSelected: isSelected || isFocused
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    AccountMonogramView(
                        email: account.email,
                        restricted: account.isRestricted,
                        size: 32,
                        isActive: isActive,
                        masked: store.isAccountMasked
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        let shownTitle = store.displayTitle(for: account)
                        let shownEmail = store.displayEmail(account.email)

                        HStack(spacing: 6) {
                            Text(shownTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(account.displayTitle == account.email ? .middle : .tail)

                            TierPillBadge(tier: account.tier)

                            if let badge = account.restrictionBadgeText {
                                SemanticMicroPill(
                                    text: badge,
                                    color: account.validationBlocked && !account.banned ? AppleTokens.warning : AppleTokens.critical
                                )
                            }

                            if account.priority != 50 {
                                Text("P\(account.priority)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        if account.displayTitle != account.email {
                            Text(shownEmail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    Button {
                        Task { await store.refreshQuota(accountId: account.id) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .symbolEffect(.rotate, isActive: isRefreshing)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(isRefreshing)
                    .help("刷新该账号配额")
                }

                HairlineDivider()

                VStack(spacing: 10) {
                    DualTrackPoolView(
                        pool: .gemini,
                        poolName: "Gemini",
                        tint: AppleTokens.geminiTint,
                        snapshot: gSnap,
                        compact: true,
                        displayWindow: store.config.quotaDisplayWindow
                    )

                    DualTrackPoolView(
                        pool: .claude,
                        poolName: "Claude",
                        tint: AppleTokens.claudeTint,
                        snapshot: cSnap,
                        compact: true,
                        displayWindow: store.config.quotaDisplayWindow
                    )
                }
                .opacity(account.isRestricted ? 0.38 : 1.0)
                .saturation(account.isRestricted ? 0.2 : 1.0)

                HairlineDivider()

                HStack(spacing: 8) {
                    if let reason = account.restrictionReason {
                        Text(reason)
                            .font(.caption2)
                            .foregroundStyle((account.validationBlocked && !account.banned ? AppleTokens.warning : AppleTokens.critical).opacity(0.9))
                            .lineLimit(1)
                    } else if !account.tags.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(account.tags.prefix(2), id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(AppleTokens.elevatedSurface, in: Capsule())
                            }
                        }
                    } else if !activeHosts.isEmpty {
                        HStack(spacing: 5) {
                            StatusDot(color: AppleTokens.healthy, size: 6)
                            Text(activeHosts.map(\.displayName).joined(separator: " · "))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        Text("点击右侧图标热切宿主")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if account.isRestricted {
                        HStack(spacing: 5) {
                            if let urlStr = account.banAppealUrl ?? account.validationUrl,
                               let url = URL(string: urlStr) {
                                Button(account.banned ? "申诉" : "验证") {
                                    store.openURLInBrowser(url)
                                }
                                .buttonStyle(.bordered)
                                .tint(account.banned ? AppleTokens.critical : AppleTokens.warning)
                                .controlSize(.mini)
                            }
                            Button("复检") {
                                Task { await store.probeBan(accountId: account.id) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    } else {
                        InlineHostRelayStrip(account: account, activeHosts: activeHosts)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpenDetail)
        .contextMenu {
            AccountContextMenuItems(account: account, onOpenDetail: onOpenDetail)
        }
    }
}

// MARK: - Shared Account Context Menu

struct AccountContextMenuItems: View {
    @Environment(AppStore.self) private var store
    let account: Account
    let onOpenDetail: () -> Void

    var body: some View {
        Button {
            onOpenDetail()
        } label: {
            Label("在检查器中查看详情", systemImage: "sidebar.right")
        }

        if !account.isRestricted {
            Menu("热切至本地宿主") {
                ForEach(TargetHost.allCases) { host in
                    Button {
                        Task { await store.switchAccount(id: account.id, target: host) }
                    } label: {
                        Label(host.fullTitle, systemImage: host.symbolName)
                    }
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

        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(account.email, forType: .string)
            store.showToast("已复制邮箱地址", symbol: "doc.on.doc.fill", tone: .info)
        } label: {
            Label("复制邮箱地址", systemImage: "doc.on.doc")
        }

        Divider()

        Button {
            Task { await store.setAccountDisabled(id: account.id, disabled: !account.disabled) }
        } label: {
            Label(account.disabled ? "重新启用账号" : "暂停/禁用账号", systemImage: account.disabled ? "checkmark.circle" : "pause.circle")
        }

        Button(role: .destructive) {
            Task { await store.deleteAccounts(ids: [account.id]) }
        } label: {
            Label("删除账号", systemImage: "trash")
        }
    }
}
