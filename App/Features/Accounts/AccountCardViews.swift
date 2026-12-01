import AntigravityCore
import SwiftUI

struct AccountGridCardView: View {
    @Environment(AppStore.self) private var store
    let account: Account
    let activeHosts: [TargetHost]
    let onOpenDetail: () -> Void

    private var isRefreshing: Bool {
        store.refreshingAccountIds.contains(account.id)
    }

    var body: some View {
        let empty = DualPoolWindowSnapshot()
        let border: Color? = account.isRestricted ? .red : (activeHosts.isEmpty ? nil : .green)

        AppleSurfaceCard(
            accentBorder: border,
            accentGlow: border,
            interactive: true,
            cornerRadius: 22,
            padding: EdgeInsets(top: 14, leading: 15, bottom: 13, trailing: 15)
        ) {
            VStack(alignment: .leading, spacing: 9) {
                // Header
                HStack(spacing: 10) {
                    AccountMonogramView(
                        email: account.email,
                        tier: account.tier,
                        restricted: account.isRestricted,
                        size: 36
                    )

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 6) {
                            Text(account.email)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            SemanticCapsuleBadge(
                                text: account.tier.rawValue,
                                color: AppleTokens.tierColor(for: account.tier)
                            )
                        }

                        if let reason = account.restrictionReason {
                            Text(reason)
                                .font(.caption2)
                                .foregroundStyle(.red)
                                .lineLimit(1)
                        } else {
                            let tagStr = account.tags.isEmpty
                                ? "优先级 P\(account.priority)"
                                : "P\(account.priority) · " + account.tags.map { "#\($0)" }.joined(separator: " ")
                            Text(tagStr)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpenDetail)

                // Dual 5h / 7d Panels with Real Model Icons
                DualWindowQuotaView(
                    pool: .gemini,
                    poolName: "Gemini",
                    tint: AppleTokens.geminiTint,
                    snapshot: account.quota?.dualPoolSnapshot(for: .gemini) ?? empty,
                    compact: true
                )
                .onTapGesture(perform: onOpenDetail)

                DualWindowQuotaView(
                    pool: .claude,
                    poolName: "Claude",
                    tint: AppleTokens.claudeTint,
                    snapshot: account.quota?.dualPoolSnapshot(for: .claude) ?? empty,
                    compact: true
                )
                .onTapGesture(perform: onOpenDetail)

                // Footer Actions
                HStack(spacing: 6) {
                    if account.isRestricted {
                        SemanticCapsuleBadge(text: account.banned ? "封禁" : "受限", color: .red)
                    } else if !activeHosts.isEmpty {
                        HStack(spacing: 4) {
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
                    } else {
                        Text("同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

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

                    AccountSwitchMenuButton(account: account, labelTitle: "一键切号")
                }
            }
        }
        .contextMenu {
            AccountContextMenuItems(account: account, onOpenDetail: onOpenDetail)
        }
    }
}

struct AccountListRowView: View {
    @Environment(AppStore.self) private var store
    let account: Account
    let activeHosts: [TargetHost]
    let onOpenDetail: () -> Void

    private var isRefreshing: Bool {
        store.refreshingAccountIds.contains(account.id)
    }

    var body: some View {
        let empty = DualPoolWindowSnapshot()
        let border: Color? = account.isRestricted ? .red : (activeHosts.isEmpty ? nil : .green)

        AppleSurfaceCard(
            accentBorder: border,
            accentGlow: border,
            interactive: true,
            cornerRadius: 20,
            padding: EdgeInsets(top: 13, leading: 16, bottom: 13, trailing: 15)
        ) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    AccountMonogramView(
                        email: account.email,
                        tier: account.tier,
                        restricted: account.isRestricted,
                        size: 32
                    )

                    Text(account.email)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    SemanticCapsuleBadge(
                        text: account.tier.rawValue,
                        color: AppleTokens.tierColor(for: account.tier)
                    )

                    if account.isRestricted {
                        SemanticCapsuleBadge(text: account.banned ? "封禁" : "受限", color: .red)
                    } else if !activeHosts.isEmpty {
                        HStack(spacing: 4) {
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

                    Spacer(minLength: 6)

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

                    Button(action: onOpenDetail) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }

                if let reason = account.restrictionReason {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    let tagsPart = account.tags.isEmpty ? "" : " · " + account.tags.map { "#\($0)" }.joined(separator: " ")
                    Text("P\(account.priority) · 同步 \(AppFormatters.relativeDate(timestamp: account.quota?.lastUpdated ?? 0))\(tagsPart)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    DualWindowQuotaView(
                        pool: .gemini,
                        poolName: "Gemini",
                        tint: AppleTokens.geminiTint,
                        snapshot: account.quota?.dualPoolSnapshot(for: .gemini) ?? empty,
                        compact: true
                    )
                    DualWindowQuotaView(
                        pool: .claude,
                        poolName: "Claude",
                        tint: AppleTokens.claudeTint,
                        snapshot: account.quota?.dualPoolSnapshot(for: .claude) ?? empty,
                        compact: true
                    )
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
