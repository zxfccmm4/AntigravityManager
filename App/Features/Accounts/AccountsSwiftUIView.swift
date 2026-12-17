import AntigravityCore
import AppKit
import SwiftUI

/// Pulse-style Account Pool Master-Detail View:
/// - Clean Pulse header (`账号池` + search capsule + sort menu + probe & add buttons)
/// - Crisp matte cards on Pulse canvas (light & dark adaptive)
/// - Explicit full-height HStack layout (avoids HSplitView zero-height collapse inside NSHostingController)
struct AccountsSwiftUIView: View {
    let store: AppStore

    @State private var searchText = ""
    @State private var sortOrder: AccountSortOrder = .quotaDesc
    @Environment(\.colorScheme) private var scheme

    private var filteredAccounts: [Account] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched = store.accounts.filter { acc in
            guard !q.isEmpty else { return true }
            return acc.email.lowercased().contains(q)
                || acc.tier.rawValue.lowercased().contains(q)
                || acc.tags.contains(where: { $0.lowercased().contains(q) })
        }
        return SmartPickEngine.sort(matched, by: sortOrder, preference: store.config.defaultPoolPreference)
    }

    private var selectedAccount: Account? {
        if let id = store.selectedAccountDetailId, let found = filteredAccounts.first(where: { $0.id == id }) {
            return found
        }
        return filteredAccounts.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Pulse Page Header
            PulsePageHeader(
                title: "账号池",
                subtitle: "共 \(store.accounts.count) 个账号 · \(store.healthyAccountCount) 个可用 · 池均 G \(Int(store.avgGeminiPercentage.rounded()))% / C \(Int(store.avgClaudePercentage.rounded()))%"
            ) {
                HStack(spacing: 8) {
                    // Search Capsule
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("搜索邮箱、标签或等级", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule()
                            .fill(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.055))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(PulseTheme.cardBorder(scheme), lineWidth: 0.5)
                    )
                    .frame(width: 196)

                    // Sort Menu (non-truncating pill)
                    Menu {
                        ForEach(AccountSortOrder.allCases) { order in
                            Button {
                                sortOrder = order
                            } label: {
                                Text(order == sortOrder ? "✓ \(order.displayName)" : order.displayName)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(sortOrder.displayName)
                                .font(.system(size: 11.5, weight: .medium))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(
                            Capsule()
                                .fill(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.055))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(PulseTheme.cardBorder(scheme), lineWidth: 0.5)
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()

                    PulseCircleButton(
                        symbol: "checkmark.shield",
                        helpText: "全池封禁检测",
                        isDisabled: store.isProbingAllBans || store.isRefreshingAll || store.accounts.isEmpty
                    ) {
                        Task { await store.probeAllBans() }
                    }

                    PulseCircleButton(
                        symbol: "arrow.clockwise",
                        helpText: "刷新全部配额",
                        isDisabled: store.isRefreshingAll
                    ) {
                        Task { await store.refreshAllQuotas() }
                    }

                    Button {
                        store.isAddAccountSheetPresented = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                            Text("添加账号")
                                .font(.system(size: 11.5, weight: .semibold))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.accentColor))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 12)

            // Master-Detail Columns (Explicit full height so rows always render cleanly)
            HStack(alignment: .top, spacing: 12) {
                // Left: Account List inside Pulse Card
                ScrollView(.vertical, showsIndicators: false) {
                    PulseCard(padding: 8) {
                        if filteredAccounts.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "person.2.slash")
                                    .font(.system(size: 24))
                                    .foregroundStyle(.tertiary)
                                Text(store.accounts.isEmpty ? "暂无账号，点击右上角「添加账号」导入" : "没有匹配的账号")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 240)
                        } else {
                            LazyVStack(spacing: 3) {
                                ForEach(filteredAccounts) { acc in
                                    PulseAccountTableRow(
                                        account: acc,
                                        displayEmail: store.displayEmail(acc.email),
                                        boundHosts: store.activeHosts(for: acc),
                                        displayWindow: store.config.quotaDisplayWindow,
                                        masked: store.isAccountMasked,
                                        isSelected: selectedAccount?.id == acc.id
                                    ) {
                                        store.selectedAccountDetailId = acc.id
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Right: Pulse Inspector
                ScrollView(.vertical, showsIndicators: false) {
                    if let acc = selectedAccount {
                        inspectorContent(for: acc)
                            .padding(.bottom, 20)
                    } else {
                        PulseCard {
                            ContentUnavailableView("未选择账号", systemImage: "person.2", description: Text("点击左侧列表查看双池配额与快捷切号"))
                                .frame(maxWidth: .infinity, minHeight: 280)
                        }
                    }
                }
                .frame(width: 356)
                .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PulseTheme.canvasBackground(scheme))
    }

    // MARK: - Inspector

    private func inspectorContent(for acc: Account) -> some View {
        let bound = store.activeHosts(for: acc)
        let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        return VStack(alignment: .leading, spacing: 12) {
            // Identity Card
            PulseCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 11) {
                        SwiftUIAvatar(
                            email: acc.email,
                            tier: acc.tier,
                            isRestricted: acc.isRestricted,
                            masked: store.isAccountMasked,
                            size: 38
                        )

                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 6) {
                                Text(store.displayEmail(acc.email))
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                PulseStatusPill(
                                    text: acc.restrictionBadgeText ?? acc.tier.rawValue,
                                    tint: acc.isRestricted ? PulseTheme.red : tierColor(acc.tier)
                                )
                            }
                            Text(bound.isEmpty ? "备用账号 · 优先级 \(acc.priority)" : "已绑：\(bound.map(\.displayName).joined(separator: " · "))")
                                .font(.system(size: 11))
                                .foregroundStyle(bound.isEmpty ? Color.secondary : PulseTheme.green)
                        }
                    }

                    if acc.isRestricted {
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .foregroundStyle(PulseTheme.red)
                            Text(acc.restrictionReason ?? "账号受限，无法切换")
                                .font(.system(size: 11.5))
                                .foregroundStyle(PulseTheme.red)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(PulseTheme.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            // Dual-Pool Quota Card
            PulseCard {
                VStack(alignment: .leading, spacing: 12) {
                    PulseCardHeader(icon: "gauge.with.dots.needle.67percent", title: "双池配额明细", tint: PulseTheme.blue)

                    poolBreakdownBlock(
                        title: "Gemini",
                        snapshot: gs,
                        tint: PulseTheme.blue
                    )

                    Divider().opacity(0.15)

                    poolBreakdownBlock(
                        title: "Claude",
                        snapshot: cs,
                        tint: PulseTheme.amber
                    )
                }
            }

            // Quick Host Switch Card
            PulseCard {
                VStack(alignment: .leading, spacing: 10) {
                    PulseCardHeader(icon: "bolt.fill", title: "快速切号", tint: PulseTheme.green)

                    Button {
                        Task { await store.switchAccount(id: acc.id, target: .all) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.fill")
                            Text("切至全部宿主")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor))
                    }
                    .buttonStyle(.plain)
                    .disabled(acc.isRestricted || store.switchingHost != nil)

                    HStack(spacing: 6) {
                        ForEach(TargetHost.individualHosts) { host in
                            let isBound = bound.contains(host)
                            Button {
                                Task { await store.switchAccount(id: acc.id, target: host) }
                            } label: {
                                Text(host.displayName)
                                    .font(.system(size: 11.5, weight: isBound ? .semibold : .medium))
                                    .foregroundStyle(isBound ? PulseTheme.green : .primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isBound ? PulseTheme.green.opacity(0.15) : PulseTheme.cardElevatedBackground(scheme))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(isBound ? PulseTheme.green.opacity(0.45) : PulseTheme.cardBorder(scheme), lineWidth: 0.6)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(acc.isRestricted || store.switchingHost != nil)
                        }
                    }
                }
            }

            // Account Actions Card
            PulseCard {
                VStack(alignment: .leading, spacing: 9) {
                    PulseCardHeader(icon: "slider.horizontal.3", title: "账号操作", tint: PulseTheme.slate)

                    HStack(spacing: 8) {
                        pulseOutlineAction("刷新配额", icon: "arrow.clockwise") {
                            Task { await store.refreshQuota(accountId: acc.id) }
                        }
                        .disabled(store.refreshingAccountIds.contains(acc.id))

                        pulseOutlineAction("封禁探针", icon: "checkmark.shield") {
                            Task { await store.probeBan(accountId: acc.id) }
                        }
                    }

                    HStack(spacing: 8) {
                        pulseOutlineAction(acc.disabled ? "启用账号" : "禁用账号", icon: acc.disabled ? "play.circle" : "pause.circle") {
                            Task { await store.setAccountDisabled(id: acc.id, disabled: !acc.disabled) }
                        }

                        if acc.isRestricted {
                            pulseOutlineAction("解除锁定", icon: "lock.open") {
                                Task { await store.unblockAccount(id: acc.id) }
                            }
                        } else {
                            pulseOutlineAction("删除账号", icon: "trash", destructive: true) {
                                confirmDelete(acc)
                            }
                        }
                    }

                    if acc.isRestricted {
                        pulseOutlineAction("删除账号", icon: "trash", destructive: true) {
                            confirmDelete(acc)
                        }
                    }
                }
            }
        }
    }

    private func poolBreakdownBlock(title: String, snapshot: DualPoolWindowSnapshot, tint: Color) -> some View {
        let reset5h = AppFormatters.countdown(fromISO: snapshot.fiveHourResetTime, remainingPercent: snapshot.fiveHourPercent) ?? "—"
        let reset7d = AppFormatters.countdown(fromISO: snapshot.weeklyResetTime, remainingPercent: snapshot.weeklyPercent) ?? "—"

        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(title) 5h")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(AppFormatters.quotaPercent(snapshot.fiveHourPercent)) · \(reset5h)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                PulseThinBar(fraction: (snapshot.fiveHourPercent ?? 0) / 100.0, tint: tint, height: 5)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(title) 7d")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(AppFormatters.quotaPercent(snapshot.weeklyPercent)) · \(reset7d)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                PulseThinBar(fraction: (snapshot.weeklyPercent ?? 0) / 100.0, tint: tint.opacity(0.65), height: 4)
            }
        }
    }

    private func pulseOutlineAction(_ title: String, icon: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(destructive ? PulseTheme.red : .primary)
            .frame(maxWidth: .infinity)
            .frame(height: 29)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(PulseTheme.cardElevatedBackground(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(destructive ? PulseTheme.red.opacity(0.3) : PulseTheme.cardBorder(scheme), lineWidth: 0.6)
            )
        }
        .buttonStyle(.plain)
    }

    private func confirmDelete(_ acc: Account) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "确认删除账号？"
        alert.informativeText = "将从本地移除 \(store.displayEmail(acc.email))，此操作不可撤销。"
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            Task { await store.deleteAccounts(ids: [acc.id]) }
        }
    }

    private func tierColor(_ tier: SubscriptionTier) -> Color {
        switch tier {
        case .ultra: return PulseTheme.pink
        case .pro: return PulseTheme.blue
        case .enterprise: return PulseTheme.cyan
        case .free: return PulseTheme.slate
        }
    }
}

// MARK: - Pulse Account List Row

private struct PulseAccountTableRow: View {
    let account: Account
    let displayEmail: String
    let boundHosts: [TargetHost]
    let displayWindow: QuotaDisplayWindow
    let masked: Bool
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let gs = account.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cs = account.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
        let gPct = gs.percent(for: displayWindow)
        let cPct = cs.percent(for: displayWindow)

        Button(action: onSelect) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isSelected
                                ? Color.white.opacity(0.22)
                                : (account.isRestricted ? PulseTheme.red.opacity(0.18) : (!boundHosts.isEmpty ? PulseTheme.green.opacity(0.18) : Color.primary.opacity(0.08)))
                        )
                    if account.isRestricted {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(isSelected ? .white : PulseTheme.red)
                    } else if !boundHosts.isEmpty {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(isSelected ? .white : PulseTheme.green)
                    } else {
                        Text(masked ? "•" : String(account.email.prefix(1)).uppercased())
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(isSelected ? .white : .secondary)
                    }
                }
                .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(displayEmail)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isSelected ? .white : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Text(account.restrictionBadgeText ?? account.tier.rawValue)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(isSelected ? Color.white.opacity(0.9) : (account.isRestricted ? PulseTheme.red : Color.secondary))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.07))
                            )
                    }

                    Text(boundHosts.isEmpty ? "备用 · 优先级 \(account.priority)" : "已绑：\(boundHosts.map(\.displayName).joined(separator: " · "))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.8) : (boundHosts.isEmpty ? Color.secondary : PulseTheme.green))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 12) {
                    compactBar(tag: "G", pct: gPct, tint: isSelected ? .white : PulseTheme.blue)
                    compactBar(tag: "C", pct: cPct, tint: isSelected ? .white : PulseTheme.amber)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor
                            : (isHovered ? (scheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.04)) : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private func compactBar(tag: String, pct: Double?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            HStack {
                Text(tag)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.75) : Color.secondary)
                Spacer()
                Text(AppFormatters.quotaPercent(pct))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .white : .primary)
            }
            PulseThinBar(fraction: (pct ?? 0) / 100.0, tint: tint, height: 3.5)
        }
        .frame(width: 78)
    }
}
