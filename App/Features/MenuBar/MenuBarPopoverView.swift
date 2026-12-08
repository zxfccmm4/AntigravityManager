import AntigravityCore
import AppKit
import SwiftUI

/// ClaudeBar-inspired Menu Bar Control Panel for Antigravity Manager:
/// - Atmospheric adaptive Dark/Light backdrop with subtle glow orbs & frosted glass bento cards
/// - Unified horizontal target-host + telemetry pill strip (`全部 / App / IDE / ACP / CLI | 遥测`)
/// - Active account banner with privacy email mask toggle & 1-click Smart Switch CTA
/// - 2-column Bento quota stat cards with large rounded numerals, gradient progress bars & reset countdowns
/// - Single-scroll 1-click account switcher list & ClaudeBar-style golden 24h telemetry chart
/// - Floating pill footer action bar (`主窗口`, `刷新`, `设置`, `退出`)
struct MenuBarPopoverView: View {
    enum Tab: Hashable, Identifiable {
        case host(TargetHost)
        case telemetry

        var id: String {
            switch self {
            case .host(let h): return "host-\(h.rawValue)"
            case .telemetry: return "telemetry"
            }
        }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var systemColorScheme

    let onOpenMain: () -> Void
    let onOpenSettings: () -> Void
    let onClose: () -> Void
    let onQuit: () -> Void

    @State private var activeTab: Tab

    private var hideAccountEmail: Bool {
        store.isAccountMasked
    }

    init(
        initialTab: Tab = .host(.all),
        onOpenMain: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onClose: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self._activeTab = State(initialValue: initialTab)
        self.onOpenMain = onOpenMain
        self.onOpenSettings = onOpenSettings
        self.onClose = onClose
        self.onQuit = onQuit
    }

    private let panelWidth: CGFloat = 400
    private let panelRadius: CGFloat = 18

    private var effectiveScheme: ColorScheme {
        store.preferredColorScheme ?? systemColorScheme
    }

    private var palette: MenuBarPalette {
        MenuBarPalette(colorScheme: effectiveScheme)
    }

    private var selectedTargetHost: TargetHost {
        if case .host(let host) = activeTab { return host }
        return .all
    }

    private var displayedAccount: Account? {
        switch activeTab {
        case .host(.all), .telemetry:
            return store.primaryActiveAccount
        case .host(let host):
            return store.account(forHost: host) ?? store.primaryActiveAccount
        }
    }

    private var overallHeaderStatus: (text: String, color: Color, pulsing: Bool) {
        if let switching = store.switchingHost {
            return ("热切 \(switching.displayName)", palette.coralAccent, true)
        }
        if store.isRefreshingAll {
            return ("同步中", palette.purpleVibrant, true)
        }
        if store.accounts.isEmpty {
            return ("未配置", palette.textTertiary, false)
        }
        guard let acc = displayedAccount else {
            return ("未绑定", palette.statusWarning, false)
        }
        if acc.isRestricted {
            return (acc.restrictionBadgeText ?? "受限", palette.statusCritical, false)
        }
        let window = store.config.quotaDisplayWindow
        let gVal = acc.quota?.dualPoolSnapshot(for: .gemini).percent(for: window)
        let cVal = acc.quota?.dualPoolSnapshot(for: .claude).percent(for: window)
        let levels = [QuotaHealthLevel(percent: gVal), QuotaHealthLevel(percent: cVal)].filter { $0 != .unknown }
        let worst = QuotaHealthLevel.worst(levels)
        return (worst.badgeText, palette.statusColor(for: worst), false)
    }

    private var scrollMaxHeight: CGFloat {
        let visibleHeight = NSScreen.main?.visibleFrame.height ?? 860
        return max(360, min(620, visibleHeight - 210))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ClaudeBarBackdrop(palette: palette)

            VStack(spacing: 0) {
                headerView
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 12)

                if let alert = store.activeLowQuotaAlert {
                    lowQuotaAlertBannerCard(alert)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                pillStrip
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 11) {
                        if case .telemetry = activeTab {
                            telemetryContent
                        } else {
                            hostContent
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                    .padding(.bottom, 14)
                }
                .frame(maxHeight: scrollMaxHeight)
                .id(activeTab.id)

                actionBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 14)
            }

            if let toast = store.currentToast {
                inlineToastBanner(toast)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 60)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: panelWidth)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: panelRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: panelRadius, style: .continuous)
                .stroke(palette.panelBorder, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .background(keyboardShortcuts)
        .animation(.spring(duration: 0.24, bounce: 0.12), value: store.activeLowQuotaAlert?.id)
        .preferredColorScheme(store.preferredColorScheme)
    }

    // MARK: - Band 1: Brand Header

    private var headerView: some View {
        let status = overallHeaderStatus

        return HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(palette.controlFill)
                    .frame(width: 38, height: 38)
                    .overlay(
                        Circle()
                            .stroke(palette.coralAccent.opacity(0.38), lineWidth: 1.5)
                    )
                    .shadow(color: palette.pinkHot.opacity(0.18), radius: 5, y: 2)

                if let appIcon = AppIconResolver.icon(for: .app) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                } else {
                    BrandMarkIcon(size: 24)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Antigravity")
                    .font(.system(size: 17.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text(headerSubtitle)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            // ClaudeBar Signature Status Pill
            HStack(spacing: 6) {
                ClaudeBarPulsingDot(color: status.color, isPulsing: status.pulsing)

                Text(status.text)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .fixedSize()
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background(Capsule().fill(palette.controlFill))
            .overlay(
                Capsule()
                    .stroke(status.color.opacity(palette.isDark ? 0.50 : 0.42), lineWidth: 1)
            )
            .shadow(color: status.color.opacity(0.14), radius: 5, y: 1)
        }
    }

    private var headerSubtitle: String {
        if let switching = store.switchingHost {
            return "正在热切 \(switching.fullTitle)…"
        }
        if store.isRefreshingAll {
            return "正在同步账号配额与遥测…"
        }
        if store.accounts.isEmpty {
            return "AI 账号与配额总控"
        }
        if store.bannedAccountCount > 0 {
            return "\(store.healthyAccountCount)/\(store.accounts.count) 可用 · \(store.bannedAccountCount) 封禁 · \(store.runningHostsCount) 运行"
        }
        return "\(store.healthyAccountCount)/\(store.accounts.count) 账号可用 · \(store.runningHostsCount) 宿主运行"
    }

    // MARK: - Band 1.5: 5h Low-Quota Alert & Auto-Switch Prompt Card

    private func lowQuotaAlertBannerCard(_ alert: LowQuotaAlertPayload) -> some View {
        let isAuto = alert.autoSwitchEnabled && alert.recommendedCandidate != nil
        let remaining = store.lowQuotaCountdownRemaining
        let totalSecs = max(1, alert.autoSwitchDelaySeconds)
        let countdownFraction = remaining.map { Double(max(0, $0)) / Double(totalSecs) } ?? 0
        let accentColor = isAuto ? palette.statusCritical : palette.statusWarning
        let isSwitching = store.switchingHost != nil

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                ClaudeBarPulsingDot(color: accentColor, isPulsing: true)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text("5 小时额度已达界限")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(palette.textPrimary)

                        if alert.isPreview {
                            Text("预览")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.purpleVibrant)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(palette.purpleVibrant.opacity(0.16), in: Capsule())
                        }
                    }

                    Text("\(store.menuBarDisplayEmail(alert.account.email)) · \(alert.breachSummaryText)（低于 \(alert.thresholdPercent)%）")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 4)

                if isAuto, let sec = remaining {
                    Text("\(sec)s 后切换")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3)
                        .background(accentColor, in: Capsule())
                        .fixedSize()
                } else {
                    Text("请确认")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(accentColor.opacity(0.16), in: Capsule())
                        .fixedSize()
                }
            }

            if let candidate = alert.recommendedCandidate {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.swap")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.coralAccent)
                    Text("是否热切\(alert.scopeLabel)至 \(store.menuBarDisplayEmail(candidate.account.email))？（\(candidate.reason)）")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.controlFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                Text("当前暂无高于 \(alert.thresholdPercent)% 阈值的备用健康账号，可先添加新账号或稍后重试。")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isAuto, remaining != nil {
                ClaudeBarGradientBar(
                    fraction: countdownFraction,
                    gradient: LinearGradient(
                        colors: [palette.statusWarning, palette.statusCritical, palette.pinkHot],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    height: 4.5
                )
            }

            HStack(spacing: 8) {
                if alert.recommendedCandidate != nil {
                    Button {
                        Task { await store.confirmLowQuotaSwitch(isAutoTriggered: false) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(isSwitching ? "切换中…" : "立即切换账号")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6.5)
                        .background(Capsule().fill(palette.accentGradient))
                        .shadow(color: palette.pinkHot.opacity(0.28), radius: 5, y: 2)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSwitching)

                    Button {
                        store.dismissLowQuotaAlert(userCancelled: true)
                    } label: {
                        Text(isAuto ? "取消自动切换" : "暂不切换")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(Capsule().fill(palette.controlFill))
                            .overlay(Capsule().stroke(palette.controlBorder, lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        store.dismissLowQuotaAlert(userCancelled: false)
                        store.isAddAccountSheetPresented = true
                        onOpenMain()
                    } label: {
                        Label("添加备用账号", systemImage: "person.badge.plus")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6.5)
                            .background(Capsule().fill(palette.accentGradient))
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.dismissLowQuotaAlert(userCancelled: true)
                    } label: {
                        Text("知道了")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(Capsule().fill(palette.controlFill))
                            .overlay(Capsule().stroke(palette.controlBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.cardGradient)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(accentColor.opacity(palette.isDark ? 0.14 : 0.08))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(accentColor.opacity(palette.isDark ? 0.55 : 0.42), lineWidth: 1.1)
        )
        .shadow(color: accentColor.opacity(0.18), radius: 8, y: 2)
    }

    // MARK: - Band 2: Unified Host & Telemetry Pill Strip

    private var pillStrip: some View {
        HStack(spacing: 4) {
            ForEach([TargetHost.all, .app, .ide, .plugin, .agy]) { host in
                let status = store.hostStatus(for: host)
                let installed = host == .all || status?.installed == true
                let running = host != .all && status?.running == true
                let isSelected = activeTab == .host(host)

                ClaudeBarNavPill(
                    title: host.displayName,
                    isSelected: isSelected,
                    isEnabled: installed,
                    isRunning: running,
                    icon: {
                        HostAppIconView(host: host, size: 12, showShadow: false)
                            .opacity(installed ? 1.0 : 0.55)
                    }
                ) {
                    withAnimation(.easeOut(duration: 0.16)) {
                        activeTab = .host(host)
                    }
                }
                .help(hostPillHelp(host: host, status: status))
            }

            RoundedRectangle(cornerRadius: 1)
                .fill(palette.dividerColor)
                .frame(width: 1.5, height: 14)
                .padding(.horizontal, 1)

            ClaudeBarNavPill(
                title: "遥测",
                isSelected: activeTab == .telemetry,
                isEnabled: true,
                isRunning: false,
                icon: {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 10, weight: .semibold))
                }
            ) {
                withAnimation(.easeOut(duration: 0.16)) {
                    activeTab = .telemetry
                }
            }
            .help("今日用量遥测 (⌘5)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hostPillHelp(host: TargetHost, status: HostActiveStatus?) -> String {
        if host == .all { return "全部 4 宿主 (⌘0)" }
        let idx = TargetHost.individualHosts.firstIndex(of: host).map { $0 + 1 } ?? 0
        let state = status?.running == true ? "运行中" : (status?.installed == true ? "已安装" : "未检测到")
        return "\(host.fullTitle) · \(state) (⌘\(idx))"
    }

    // MARK: - Band 3A: Host / Quota / Account Switch Content

    private var hostContent: some View {
        let targetHost = selectedTargetHost
        let activeAcc = displayedAccount
        let hostStatus = targetHost == .all ? nil : store.hostStatus(for: targetHost)

        return VStack(alignment: .leading, spacing: 11) {
            // Freshness caption row (ClaudeBar "Updated Just now · via API" style)
            HStack(spacing: 6) {
                Text(freshnessSummary)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if targetHost == .all && store.isSplitHostBound {
                    Text("多宿主分绑")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.coralAccent)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(palette.coralAccent.opacity(0.14), in: Capsule())
                } else if let hostStatus {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(hostStatus.running ? palette.statusHealthy : palette.textTertiary)
                            .frame(width: 5.5, height: 5.5)
                        Text(hostStatus.running ? "运行中" : (hostStatus.installed ? "已就绪" : "未安装"))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(hostStatus.running ? palette.statusHealthy : palette.textTertiary)
                    }
                }
            }
            .padding(.horizontal, 2)

            // Active Account Banner Card with Privacy Toggle + Smart Switch CTA
            activeAccountBannerCard(account: activeAcc, targetHost: targetHost, hostStatus: hostStatus)

            // 2-Column Bento Quota Cards (Hero)
            if let acc = activeAcc {
                let items = buildQuotaBentoItems(for: acc)
                if !items.isEmpty {
                    TwoColumnBentoGrid(items: items, id: \.id, spacing: 10) { item in
                        BentoQuotaStatCard(item: item)
                    }
                }
            } else {
                emptyAccountsCard
            }

            // Quick-Switch Accounts Bento Card
            quickSwitchAccountsSection(targetHost: targetHost, activeAccount: activeAcc)
        }
    }

    private var freshnessSummary: String {
        let synced = AppFormatters.relativeDate(date: store.lastRefreshDate)
        return "更新于 \(synced) · \(store.config.defaultStrategy.displayName)"
    }

    private func activeAccountBannerCard(
        account: Account?,
        targetHost: TargetHost,
        hostStatus: HostActiveStatus?
    ) -> some View {
        let displayEmail = account.map { MenuBarEmailMask.format($0.email, masked: hideAccountEmail) }
            ?? hostStatus?.activeEmail.map { MenuBarEmailMask.format($0, masked: hideAccountEmail) }
            ?? "尚未绑定账号"
        let initial = (account?.email ?? hostStatus?.activeEmail)?.first.map { String($0).uppercased() } ?? "A"
        let isSwitching = store.switchingHost != nil

        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(palette.avatarGradient)
                    .frame(width: 34, height: 34)
                if hideAccountEmail {
                    Image(systemName: "person.fill")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(Color.white)
                } else {
                    Text(initial)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(displayEmail)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if account != nil || hostStatus?.activeEmail != nil {
                        Button {
                            store.toggleAccountMasking(showToast: false)
                        } label: {
                            Image(systemName: hideAccountEmail ? "eye.slash.fill" : "eye.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(hideAccountEmail ? palette.coralAccent : palette.textTertiary)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.plain)
                        .help(hideAccountEmail ? "显示完整账号信息（同步主窗口）" : "全局隐藏账号邮箱与昵称（同步主窗口）")
                    }

                    if let account {
                        if let badge = account.restrictionBadgeText {
                            Text(badge)
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(palette.statusCritical))
                                .fixedSize()
                        } else {
                            Text(account.tier.rawValue)
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule().fill(tierBadgeColor(account.tier))
                                )
                                .fixedSize()
                        }
                    }
                }

                Text(activeCardSubtitle(account: account, targetHost: targetHost))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(account?.isRestricted == true ? palette.statusCritical : palette.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            // Integrated One-Click Smart Switch Pill CTA
            Button {
                Task { await store.smartSwitch(target: targetHost) }
            } label: {
                HStack(spacing: 4.5) {
                    if isSwitching {
                        ProgressView()
                            .controlSize(.mini)
                            .frame(width: 11, height: 11)
                            .tint(.white)
                    } else {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    Text(isSwitching ? "切号中" : "热切")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .fixedSize()
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6.5)
                .background(
                    Capsule().fill(
                        store.recommendation == nil || isSwitching
                            ? LinearGradient(colors: [palette.textTertiary.opacity(0.55), palette.textTertiary.opacity(0.45)], startPoint: .leading, endPoint: .trailing)
                            : palette.accentGradient
                    )
                )
                .shadow(
                    color: store.recommendation == nil || isSwitching ? .clear : palette.pinkHot.opacity(0.32),
                    radius: 6,
                    y: 2
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(store.recommendation == nil || isSwitching)
            .help(smartSwitchTooltip(targetHost: targetHost))
        }
        .claudeBarCard(
            cornerRadius: 14,
            padding: EdgeInsets(top: 10, leading: 11, bottom: 10, trailing: 11)
        )
        .overlay {
            if account?.isRestricted == true {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(palette.statusCritical.opacity(0.55), lineWidth: 1.1)
                    .allowsHitTesting(false)
            }
        }
    }

    private func activeCardSubtitle(account: Account?, targetHost: TargetHost) -> String {
        if let account, account.isRestricted {
            return account.restrictionReason ?? "当前账号受限，请立即热切"
        }
        if targetHost == .all {
            if store.isSplitHostBound {
                return "多宿主分绑中 · 下方点选可统一热切"
            }
            return "当前活跃 · 全部 4 宿主同步"
        }
        let bound = store.account(forHost: targetHost)
        if bound == nil {
            return "\(targetHost.fullTitle) 未绑定账号"
        }
        return "当前绑定 · \(targetHost.fullTitle)"
    }

    private func smartSwitchTooltip(targetHost: TargetHost) -> String {
        if let rec = store.recommendation {
            return "一键智能热切 \(targetHost.fullTitle) → \(store.menuBarDisplayEmail(rec.account.email))（\(rec.reason)）"
        }
        return "暂无可切换的健康账号"
    }

    private func tierBadgeColor(_ tier: SubscriptionTier) -> Color {
        switch tier {
        case .ultra: return palette.pinkHot
        case .pro: return palette.purpleVibrant
        case .enterprise: return Color.teal
        case .free: return palette.textTertiary
        }
    }

    private func buildQuotaBentoItems(for account: Account) -> [QuotaBentoItem] {
        let gSnap = account.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cSnap = account.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        var items: [QuotaBentoItem] = [
            QuotaBentoItem(
                id: "gemini-5h",
                index: 0,
                title: "GEMINI · 5H",
                icon: "bolt.fill",
                percent: gSnap.fiveHourPercent,
                resetISO: gSnap.fiveHourResetTime
            )
        ]

        if gSnap.weeklyPercent != nil || cSnap.weeklyPercent != nil {
            items.append(
                QuotaBentoItem(
                    id: "gemini-7d",
                    index: 1,
                    title: "GEMINI · 7D",
                    icon: "calendar.badge.clock",
                    percent: gSnap.weeklyPercent,
                    resetISO: gSnap.weeklyResetTime
                )
            )
        }

        items.append(
            QuotaBentoItem(
                id: "claude-5h",
                index: items.count,
                title: "CLAUDE · 5H",
                icon: "sparkles",
                percent: cSnap.fiveHourPercent,
                resetISO: cSnap.fiveHourResetTime
            )
        )

        if gSnap.weeklyPercent != nil || cSnap.weeklyPercent != nil {
            items.append(
                QuotaBentoItem(
                    id: "claude-7d",
                    index: items.count,
                    title: "CLAUDE · 7D",
                    icon: "calendar.badge.clock",
                    percent: cSnap.weeklyPercent,
                    resetISO: cSnap.weeklyResetTime
                )
            )
        }

        return items
    }

    private var emptyAccountsCard: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(palette.purpleVibrant.opacity(0.18))
                    .frame(width: 48, height: 48)
                Image(systemName: "person.crop.circle.badge.plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(palette.coralAccent)
            }

            Text("尚未添加 Google 账号")
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .foregroundStyle(palette.textPrimary)

            Text("打开主窗口导入或 OAuth 登录账号后，即可在此监控配额并一键热切")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .claudeBarCard(cornerRadius: 14, padding: EdgeInsets(top: 18, leading: 16, bottom: 18, trailing: 16))
    }

    private func quickSwitchAccountsSection(targetHost: TargetHost, activeAccount: Account?) -> some View {
        let healthy = store.healthyAccountsSorted
        let restricted = store.restrictedAccountsSorted

        return VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("切换账号 · \(targetHost.displayName)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .tracking(0.3)

                    Spacer()

                    Text(healthy.isEmpty ? "暂无可用" : "\(healthy.count) 个可用 · 点击即切")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                }
                .padding(.horizontal, 3)

                if healthy.isEmpty {
                    Text("暂无健康可用账号")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .claudeBarCard(cornerRadius: 14, padding: EdgeInsets(top: 14, leading: 12, bottom: 14, trailing: 12))
                } else {
                    VStack(spacing: 2) {
                        ForEach(Array(healthy.enumerated()), id: \.element.id) { index, acc in
                            let isBoundForTarget: Bool = {
                                if targetHost == .all {
                                    return !store.isSplitHostBound && acc.id == activeAccount?.id
                                }
                                return store.account(forHost: targetHost)?.id == acc.id
                            }()

                            ClaudeBarAccountRow(
                                account: acc,
                                boundHosts: store.activeHosts(for: acc),
                                isActive: isBoundForTarget,
                                masked: hideAccountEmail,
                                disabled: store.switchingHost != nil,
                                displayWindow: store.config.quotaDisplayWindow
                            ) {
                                Task { await store.switchAccount(id: acc.id, target: targetHost) }
                            }

                            if index < healthy.count - 1 {
                                Rectangle()
                                    .fill(palette.dividerColor)
                                    .frame(height: 0.75)
                                    .padding(.horizontal, 10)
                            }
                        }
                    }
                    .claudeBarCard(cornerRadius: 14, padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
                }
            }

            if !restricted.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(palette.statusCritical)
                            Text("已封禁 / 受限（\(restricted.count)）")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.statusCritical)
                                .tracking(0.3)
                        }
                        Spacer()
                        Text("不可切换")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(palette.textTertiary)
                    }
                    .padding(.horizontal, 3)

                    VStack(spacing: 2) {
                        ForEach(Array(restricted.enumerated()), id: \.element.id) { index, acc in
                            ClaudeBarRestrictedAccountRow(
                                account: acc,
                                masked: hideAccountEmail,
                                onTapBlocked: {
                                    let badge = acc.restrictionBadgeText ?? "受限"
                                    let detail = acc.bannedCode ?? acc.restrictionReason ?? "账号异常"
                                    store.showToast(
                                        "\(store.menuBarDisplayEmail(acc.email)) \(badge)（\(detail)），无法切换",
                                        symbol: "exclamationmark.shield.fill",
                                        tone: .error
                                    )
                                },
                                onOpenActionURL: { url in
                                    store.openURLInBrowser(url)
                                }
                            )

                            if index < restricted.count - 1 {
                                Rectangle()
                                    .fill(palette.dividerColor)
                                    .frame(height: 0.75)
                                    .padding(.horizontal, 10)
                            }
                        }
                    }
                    .claudeBarCard(cornerRadius: 14, padding: EdgeInsets(top: 5, leading: 6, bottom: 5, trailing: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(palette.statusCritical.opacity(0.28), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                }
            }
        }
    }

    // MARK: - Band 3B: Telemetry Content (ClaudeBar Daily Usage Bento Style)

    private var telemetryContent: some View {
        let t = store.todayTelemetry
        let cacheLevel: QuotaHealthLevel = t.totalTokens == 0 ? .unknown : (t.cacheHitRate >= 50 ? .healthy : (t.cacheHitRate >= 20 ? .warning : .critical))

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("本地零代理遥测 · 今日累计（\(t.scannedFiles) 个会话）")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.textTertiary)
                Spacer()
            }
            .padding(.horizontal, 2)

            // 2-Column Token & Cache Bento Cards
            HStack(spacing: 10) {
                // Token Usage Card
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.goldenChart)
                        Text("今日 TOKEN")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                            .tracking(0.3)
                        Spacer(minLength: 0)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        ClaudeBarAnimatedCompactCountText(
                            targetCount: t.totalTokens,
                            delay: 0.02,
                            font: .system(size: 24, weight: .heavy, design: .rounded),
                            color: palette.textPrimary,
                            glowColor: palette.goldenChart.opacity(palette.isDark ? 0.25 : 0.08),
                            glowRadius: 5
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        Spacer(minLength: 2)
                        Text("总消耗")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(palette.textTertiary)
                    }

                    ClaudeBarGradientBar(
                        fraction: t.totalTokens > 0 ? min(1.0, max(0.12, Double(t.totalOutputTokens + t.totalInputTokens) / Double(max(1, t.totalTokens)))) : 0,
                        gradient: LinearGradient(colors: [palette.goldenChart, palette.coralAccent], startPoint: .leading, endPoint: .trailing),
                        glowColor: palette.goldenChart,
                        entranceDelay: 0.04
                    )

                    Text("输入 \(AppFormatters.compactCount(t.totalInputTokens)) · 输出 \(AppFormatters.compactCount(t.totalOutputTokens))")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .claudeBarCard(interactive: true)

                // Cache Hit Card
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 5) {
                        Image(systemName: "bolt.shield.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.statusHealthy)
                        Text("缓存命中")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                            .tracking(0.3)
                        Spacer(minLength: 0)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        ClaudeBarAnimatedIntegerText(
                            target: t.cacheHitRate,
                            delay: 0.06,
                            font: .system(size: 24, weight: .heavy, design: .rounded),
                            color: palette.textPrimary,
                            glowColor: palette.statusHealthy.opacity(palette.isDark ? 0.25 : 0.08),
                            glowRadius: 5
                        )
                        Text("%")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.textTertiary)
                        Spacer(minLength: 2)
                        Text("命中率")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(palette.textTertiary)
                    }

                    ClaudeBarGradientBar(
                        fraction: t.cacheHitRate / 100.0,
                        gradient: palette.progressGradient(for: cacheLevel),
                        glowColor: palette.statusColor(for: cacheLevel),
                        entranceDelay: 0.08
                    )

                    Text("节省 \(AppFormatters.compactCount(t.totalCacheTokens)) Tokens")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.statusHealthy)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .claudeBarCard(interactive: true)
            }

            // Full-Width Throughput / Activity Card (ClaudeBar Working Time Card style)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(palette.pinkHot)
                    Text("输出效率")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .tracking(0.3)
                    Spacer()
                    Text("\(t.totalTurns) 轮对话")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    ClaudeBarAnimatedIntegerText(
                        target: t.avgTps,
                        delay: 0.10,
                        font: .system(size: 24, weight: .heavy, design: .rounded),
                        color: palette.textPrimary,
                        glowColor: palette.pinkHot.opacity(palette.isDark ? 0.28 : 0.08),
                        glowRadius: 5
                    )
                    Text("tok/s")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                    Spacer()
                    Text("平均速率")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                }

                ClaudeBarGradientBar(
                    fraction: min(1.0, t.avgTps / 120.0),
                    gradient: LinearGradient(colors: [palette.purpleVibrant, palette.pinkHot], startPoint: .leading, endPoint: .trailing),
                    glowColor: palette.pinkHot,
                    entranceDelay: 0.12
                )

                Text(telemetryEfficiencyFootnote(t))
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
            }
            .claudeBarCard(interactive: true)

            // 24-Hour Golden Bar Chart Card (ClaudeBar Daily Usage style)
            ClaudeBarHourlyChartCard(buckets: t.hourlyBuckets, totalTokens: t.totalTokens)

            // Top Models Breakdown Card
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 5) {
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.purpleVibrant)
                    Text("主力模型")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .tracking(0.3)
                    Spacer()
                    if !t.models.isEmpty {
                        Text("TOP \(min(4, t.models.count))")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textTertiary)
                    }
                }

                if t.models.isEmpty {
                    Text("今日暂无模型调用记录")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                        .padding(.vertical, 6)
                } else {
                    let maxTokens = max(1, t.models.first?.totalTokens ?? 1)
                    VStack(spacing: 8) {
                        ForEach(t.models.prefix(4)) { model in
                            let isClaude = model.model.lowercased().contains("claude")
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(model.model)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 6)
                                    Text(AppFormatters.compactCount(model.totalTokens))
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                }

                                ClaudeBarGradientBar(
                                    fraction: Double(model.totalTokens) / Double(maxTokens),
                                    gradient: isClaude
                                        ? palette.accentGradient
                                        : LinearGradient(colors: [palette.purpleVibrant, palette.statusHealthy], startPoint: .leading, endPoint: .trailing),
                                    glowColor: isClaude ? palette.coralAccent : palette.statusHealthy,
                                    height: 4.5,
                                    entranceDelay: 0.12
                                )
                            }
                        }
                    }
                }
            }
            .claudeBarCard()
        }
    }

    private func telemetryEfficiencyFootnote(_ t: TelemetrySnapshot) -> String {
        guard t.totalTurns > 0 else { return "今日暂无本地会话记录" }
        var parts: [String] = []
        if t.avgTtftMs > 0 {
            parts.append("首字延迟 \(t.avgTtftMs)ms")
        }
        parts.append("思考 Token \(AppFormatters.compactCount(t.totalThinkingTokens))")
        parts.append("输出 \(AppFormatters.compactCount(t.totalOutputTokens))")
        return parts.joined(separator: " · ")
    }

    // MARK: - Band 4: Inline Toast Banner

    private func inlineToastBanner(_ toast: ToastMessage) -> some View {
        HStack(spacing: 7) {
            Image(systemName: toast.symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(toast.tone.color)
            Text(toast.message)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(palette.isDark ? Color(red: 0.16, green: 0.11, blue: 0.28).opacity(0.96) : Color.white.opacity(0.96))
        )
        .overlay(
            Capsule()
                .stroke(toast.tone.color.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
    }

    // MARK: - Band 5: ClaudeBar Floating Action Bar

    private var actionBar: some View {
        HStack(spacing: 7) {
            ClaudeBarActionButton(
                icon: "macwindow",
                label: "主窗口",
                action: onOpenMain
            )
            .keyboardShortcut("d")
            .help("打开 Antigravity Manager 主窗口 (⌘D)")

            ClaudeBarActionButton(
                icon: "arrow.clockwise",
                label: store.isRefreshingAll ? "同步中" : "刷新",
                isLoading: store.isRefreshingAll
            ) {
                Task { await store.refreshAllQuotas() }
            }
            .keyboardShortcut("r")
            .help("刷新全部账号配额与今日遥测 (⌘R)")

            Spacer(minLength: 4)

            Menu {
                Section("余量显示周期") {
                    ForEach(QuotaDisplayWindow.allCases) { window in
                        Button {
                            store.updateConfig { $0.quotaDisplayWindow = window }
                        } label: {
                            if window == store.config.quotaDisplayWindow {
                                Label(window.displayName, systemImage: "checkmark")
                            } else {
                                Text(window.displayName)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(store.config.quotaDisplayWindow.shortTag)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(palette.textTertiary)
                }
                .padding(.horizontal, 9)
                .frame(height: 32)
                .background(Capsule().fill(palette.controlFill))
                .overlay(Capsule().stroke(palette.controlBorder, lineWidth: 1))
                .shadow(color: palette.cardShadow.opacity(0.65), radius: 3, y: 2)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("切换余量显示周期（当前：\(store.config.quotaDisplayWindow.displayName)）")

            Menu {
                Section("余量显示周期") {
                    ForEach(QuotaDisplayWindow.allCases) { window in
                        Button {
                            store.updateConfig { $0.quotaDisplayWindow = window }
                        } label: {
                            if window == store.config.quotaDisplayWindow {
                                Label(window.displayName, systemImage: "checkmark")
                            } else {
                                Text(window.displayName)
                            }
                        }
                    }
                }

                Section("菜单栏图标样式") {
                    ForEach(MenuBarIconStyle.allCases) { style in
                        Button {
                            store.updateConfig { $0.menuBarIconStyle = style }
                        } label: {
                            if style == store.config.menuBarIconStyle {
                                Label(style.displayName, systemImage: "checkmark")
                            } else {
                                Text(style.displayName)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(palette.controlFill))
                    .overlay(Circle().stroke(palette.controlBorder, lineWidth: 1))
                    .shadow(color: palette.cardShadow.opacity(0.65), radius: 3, y: 2)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("切换菜单栏图标样式（当前：\(store.config.menuBarIconStyle.displayName)）")

            ClaudeBarIconButton(
                icon: "gearshape.fill",
                helpText: "设置与诊断 (⌘,)",
                action: onOpenSettings
            )
            .keyboardShortcut(",")

            ClaudeBarIconButton(
                icon: "xmark",
                destructiveOnHover: true,
                helpText: "退出 Antigravity Manager (⌘Q)",
                action: onQuit
            )
            .keyboardShortcut("q")
        }
    }

    // MARK: - Hidden Keyboard Shortcuts

    private var keyboardShortcuts: some View {
        ZStack {
            Button("Close", action: onClose).keyboardShortcut(.cancelAction)
            Button("All") { activeTab = .host(.all) }.keyboardShortcut("0")
            Button("App") { activeTab = .host(.app) }.keyboardShortcut("1")
            Button("IDE") { activeTab = .host(.ide) }.keyboardShortcut("2")
            Button("ACP") { activeTab = .host(.plugin) }.keyboardShortcut("3")
            Button("CLI") { activeTab = .host(.agy) }.keyboardShortcut("4")
            Button("Telemetry") { activeTab = .telemetry }.keyboardShortcut("5")
        }
        .buttonStyle(.plain)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

// MARK: - Navigation Pill

private struct ClaudeBarNavPill<Icon: View>: View {
    let title: String
    let isSelected: Bool
    let isEnabled: Bool
    let isRunning: Bool
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)

        Button(action: action) {
            HStack(spacing: 3.5) {
                icon()

                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .bold : .semibold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize()

                if isRunning && !isSelected {
                    Circle()
                        .fill(palette.statusHealthy)
                        .frame(width: 4.5, height: 4.5)
                }
            }
            .foregroundStyle(
                isSelected
                    ? Color.white
                    : (isEnabled ? palette.textPrimary : palette.textSecondary.opacity(0.8))
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background {
                if isSelected {
                    Capsule().fill(palette.accentGradient)
                } else {
                    Capsule().fill(isHovered && isEnabled ? palette.controlHoverFill : palette.controlFill)
                }
            }
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : palette.controlBorder, lineWidth: 1)
            )
            .shadow(
                color: isSelected ? palette.pinkHot.opacity(0.32) : palette.cardShadow.opacity(0.5),
                radius: isSelected ? 6 : 2,
                y: isSelected ? 2 : 1
            )
            .opacity(isEnabled ? 1.0 : 0.68)
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Bento Quota Stat Card (ClaudeBar WrappedStatCard Aesthetic)

private struct QuotaBentoItem: Identifiable {
    let id: String
    let index: Int
    let title: String
    let icon: String
    let percent: Double?
    let resetISO: String?
}

private struct BentoQuotaStatCard: View {
    let item: QuotaBentoItem
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)
        let level = QuotaHealthLevel(percent: item.percent)
        let statusColor = palette.statusColor(for: level)
        let countdown = AppFormatters.countdown(fromISO: item.resetISO, remainingPercent: item.percent)
        let staggerDelay = Double(item.index) * 0.045
        let isLow = level == .critical || level == .depleted

        VStack(alignment: .leading, spacing: 7) {
            // Top Row: Icon + Uppercase Label + Colored Status Badge
            HStack(alignment: .center, spacing: 4) {
                Image(systemName: item.icon)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(statusColor)
                    .scaleEffect(isHovered && !reduceMotion ? 1.15 : 1.0)
                    .animation(.spring(duration: 0.25, bounce: 0.35), value: isHovered)

                Text(item.title)
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textSecondary)
                    .tracking(0.35)
                    .lineLimit(1)

                Spacer(minLength: 2)

                ClaudeBarStatusBadge(text: level.badgeText, color: statusColor)
            }

            // Hero Numeral Row with Rolling Counter & Subtle Ambient Aura
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                if let pct = item.percent {
                    ClaudeBarAnimatedPercentText(
                        target: pct,
                        delay: staggerDelay,
                        font: .system(size: 26, weight: .heavy, design: .rounded),
                        color: palette.textPrimary,
                        glowColor: statusColor.opacity(
                            palette.isDark
                                ? (isHovered ? 0.45 : 0.22)
                                : (isHovered ? 0.22 : 0.08)
                        ),
                        glowRadius: isHovered ? 7 : 4
                    )
                    .scaleEffect(isHovered && !reduceMotion ? 1.035 : 1.0, anchor: .leading)
                    .animation(.spring(duration: 0.22, bounce: 0.25), value: isHovered)

                    Text("%")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(isHovered ? statusColor : palette.textTertiary)
                        .animation(.easeOut(duration: 0.16), value: isHovered)
                } else {
                    Text("—")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                }

                Spacer(minLength: 4)

                Text("剩余")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.textTertiary)
                    .fixedSize()
            }

            // Signature Animated Gradient Progress Bar with Shimmer & Glow
            ClaudeBarGradientBar(
                fraction: (item.percent ?? 0) / 100.0,
                gradient: palette.progressGradient(for: level),
                glowColor: statusColor,
                height: 6,
                entranceDelay: staggerDelay,
                shimmerEnabled: true,
                isBoosted: isHovered,
                isPulsingLow: isLow
            )

            // Reset Countdown Footer
            HStack(spacing: 4) {
                Image(systemName: countdown == "满额" ? "checkmark.circle.fill" : "clock.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(countdown == "满额" ? palette.statusHealthy.opacity(0.85) : palette.textTertiary)
                Text(countdown.map { $0 == "满额" ? "当前满额" : "\($0) 后重置" } ?? "暂无重置时间")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
            .foregroundStyle(palette.textTertiary)
        }
        .background(alignment: .topLeading) {
            if palette.isDark && item.percent != nil {
                Circle()
                    .fill(statusColor.opacity(isHovered ? 0.18 : 0.08))
                    .frame(width: 72, height: 72)
                    .blur(radius: 22)
                    .offset(x: -10, y: 4)
                    .allowsHitTesting(false)
                    .animation(.easeOut(duration: 0.22), value: isHovered)
            }
        }
        .claudeBarCard(interactive: true)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Quick-Switch Account Row

private struct ClaudeBarAccountRow: View {
    let account: Account
    let boundHosts: [TargetHost]
    let isActive: Bool
    let masked: Bool
    let disabled: Bool
    let displayWindow: QuotaDisplayWindow
    let onSelect: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)
        let gs = account.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cs = account.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
        let gDisplayed = gs.percent(for: displayWindow)
        let cDisplayed = cs.percent(for: displayWindow)
        let initial = account.email.first.map { String($0).uppercased() } ?? "A"

        Button(action: onSelect) {
            HStack(spacing: 9) {
                ZStack {
                    if isActive {
                        Circle()
                            .fill(palette.accentGradient)
                            .frame(width: 24, height: 24)
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .heavy))
                            .foregroundStyle(Color.white)
                    } else {
                        Circle()
                            .fill(palette.controlFill)
                            .frame(width: 24, height: 24)
                            .overlay(Circle().stroke(palette.controlBorder, lineWidth: 0.8))
                        if masked {
                            Image(systemName: "person.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(palette.textSecondary)
                        } else {
                            Text(initial)
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(MenuBarEmailMask.format(account.email, masked: masked))
                            .font(.system(size: 12, weight: isActive ? .bold : .medium, design: .rounded))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Text(account.tier.rawValue)
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(palette.controlFill, in: Capsule())
                            .fixedSize()
                    }

                    if !boundHosts.isEmpty {
                        Text("已绑：\(boundHosts.map(\.displayName).joined(separator: " · "))")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(palette.textTertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    quotaMicroChip(tag: "G", percent: gDisplayed, palette: palette)
                    quotaMicroChip(tag: "C", percent: cDisplayed, palette: palette)

                    if isHovered && !disabled {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.coralAccent)
                            .transition(.opacity)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? palette.rowHoverFill : (isActive ? palette.rowSelectedFill : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .help("\(MenuBarEmailMask.format(account.email, masked: masked))\nGemini 5h \(fmt(gs.fiveHourPercent)) / 7d \(fmt(gs.weeklyPercent))\nClaude 5h \(fmt(cs.fiveHourPercent)) / 7d \(fmt(cs.weeklyPercent))")
    }

    private func quotaMicroChip(tag: String, percent: Double?, palette: MenuBarPalette) -> some View {
        let level = QuotaHealthLevel(percent: percent)
        let color = palette.statusColor(for: level)
        let frac = min(max((percent ?? 0) / 100.0, 0), 1)
        return VStack(spacing: 2) {
            HStack(spacing: 3) {
                Circle()
                    .fill(color)
                    .frame(width: 4.5, height: 4.5)
                    .shadow(color: color.opacity(0.6), radius: 2)
                Text("\(tag) \(fmt(percent))")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(percent == nil ? palette.textTertiary : palette.textPrimary)
                    .fixedSize()
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.progressTrack)
                    if frac > 0.01 {
                        Capsule()
                            .fill(color)
                            .frame(width: max(2.5, geo.size.width * frac))
                    }
                }
            }
            .frame(height: 1.8)
            .animation(.spring(duration: 0.45, bounce: 0.1), value: frac)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(palette.controlFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func fmt(_ val: Double?) -> String {
        AppFormatters.quotaPercent(val)
    }
}

// MARK: - Restricted / Banned Account Row (Non-Switchable Monitor Indicator)

private struct ClaudeBarRestrictedAccountRow: View {
    let account: Account
    let masked: Bool
    let onTapBlocked: () -> Void
    let onOpenActionURL: (URL) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var actionLink: (label: String, url: URL)? {
        if let appeal = account.banAppealUrl, let url = URL(string: appeal) {
            return ("申诉", url)
        }
        if let val = account.validationUrl, let url = URL(string: val) {
            return ("验证", url)
        }
        return nil
    }

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)
        let badge = account.restrictionBadgeText ?? "受限"
        let displayName = MenuBarEmailMask.format(account.email, masked: masked)
        let reasonText = account.bannedCode ?? account.restrictionReason ?? "无法切换"

        HStack(spacing: 9) {
            Button(action: onTapBlocked) {
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(palette.statusCritical.opacity(0.16))
                            .frame(width: 24, height: 24)
                        Image(systemName: account.banned ? "exclamationmark.shield.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(palette.statusCritical)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(displayName)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            Text(badge)
                                .font(.system(size: 8, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(palette.statusCritical.opacity(0.9), in: Capsule())
                                .fixedSize()
                        }

                        Text(reasonText)
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(palette.statusCritical.opacity(0.85))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let link = actionLink {
                Button {
                    onOpenActionURL(link.url)
                } label: {
                    Text(link.label)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.statusCritical)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.statusCritical.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("在浏览器中打开：\(link.url.absoluteString)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .help("\(displayName)\n状态：\(badge)\n原因：\(account.restrictionReason ?? "账号受限，无法切换")")
    }
}

// MARK: - ClaudeBar-Style 24h Golden Bar Chart Card

private struct ClaudeBarHourlyChartCard: View {
    let buckets: [HourlyTelemetryBucket]
    let totalTokens: UInt64

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredHour: Int?
    @State private var barsRevealed = false

    private let chartHeight: CGFloat = 78

    private var maxTokens: UInt64 {
        max(1, buckets.map(\.totalTokens).max() ?? 1)
    }

    private var peakHour: Int? {
        guard let peak = buckets.max(by: { $0.totalTokens < $1.totalTokens }), peak.totalTokens > 0 else {
            return nil
        }
        return peak.hour
    }

    private var dataSignature: UInt64 {
        buckets.reduce(0) { $0 &+ $1.totalTokens &* UInt64($1.hour + 1) }
    }

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                HStack(spacing: 5) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.goldenChart)
                    Text("24 小时用量分布")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.textSecondary)
                        .tracking(0.3)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 1) {
                    Text(AppFormatters.compactCount(totalTokens))
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(palette.textPrimary)
                    Text("今日总计")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.textTertiary)
                }
            }

            if let h = hoveredHour, let b = buckets.first(where: { $0.hour == h }) {
                let cachePct = b.totalTokens > 0 ? (Double(b.cacheTokens) / Double(b.totalTokens) * 100.0) : 0
                Text(String(format: "%02d:00 · %@ Tokens · 缓存 %.0f%% · %llu 轮", h, AppFormatters.compactCount(b.totalTokens), cachePct, b.turns))
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.controlFill, in: Capsule())
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            }

            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {
                    // Subtle horizontal reference guides
                    VStack {
                        dashedGuide(palette: palette)
                        Spacer()
                        dashedGuide(palette: palette)
                        Spacer()
                        dashedGuide(palette: palette)
                    }
                    .frame(height: chartHeight)

                    HStack(alignment: .bottom, spacing: 3.5) {
                        ForEach(buckets) { bucket in
                            let ratio = Double(bucket.totalTokens) / Double(maxTokens)
                            let targetH: CGFloat = bucket.totalTokens > 0 ? max(5, chartHeight * ratio) : 3
                            let displayedH: CGFloat = (barsRevealed || reduceMotion) ? targetH : 3
                            let isDimmed = hoveredHour != nil && hoveredHour != bucket.hour
                            let isFocused = hoveredHour == bucket.hour
                            let isPeak = peakHour == bucket.hour

                            VStack(spacing: 2) {
                                if isFocused || (hoveredHour == nil && isPeak) {
                                    Circle()
                                        .fill(isFocused ? palette.coralAccent : palette.goldenChart)
                                        .frame(width: 4, height: 4)
                                        .shadow(color: (isFocused ? palette.coralAccent : palette.goldenChart).opacity(0.65), radius: 3)
                                        .transition(.scale.combined(with: .opacity))
                                }

                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(
                                        bucket.totalTokens > 0
                                            ? LinearGradient(
                                                colors: isFocused
                                                    ? [palette.coralAccent, palette.pinkHot]
                                                    : (isPeak
                                                        ? [palette.goldenChart, palette.coralAccent.opacity(0.85)]
                                                        : [palette.goldenChart.opacity(0.95), palette.goldenChart.opacity(0.62)]),
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                            : LinearGradient(
                                                colors: [palette.progressTrack, palette.progressTrack],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                    )
                                    .frame(height: displayedH)
                                    .shadow(
                                        color: (isFocused ? palette.coralAccent : (isPeak ? palette.goldenChart : .clear))
                                            .opacity(bucket.totalTokens > 0 ? 0.35 : 0),
                                        radius: isFocused ? 5 : 3,
                                        y: 1
                                    )
                                    .scaleEffect(x: isFocused ? 1.15 : 1.0, y: isFocused ? 1.04 : 1.0, anchor: .bottom)
                                    .animation(
                                        reduceMotion
                                            ? nil
                                            : .spring(duration: 0.48, bounce: 0.22).delay(barsRevealed ? Double(bucket.hour) * 0.012 : 0),
                                        value: barsRevealed
                                    )
                            }
                            .frame(maxWidth: .infinity)
                            .opacity(isDimmed ? 0.35 : 1.0)
                            .animation(.spring(duration: 0.22, bounce: 0.12), value: hoveredHour)
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                withAnimation(.spring(duration: 0.2, bounce: 0.1)) {
                                    if hovering {
                                        hoveredHour = bucket.hour
                                    } else if hoveredHour == bucket.hour {
                                        hoveredHour = nil
                                    }
                                }
                            }
                        }
                    }
                    .frame(height: chartHeight + 8, alignment: .bottom)
                }

                // Clean, non-truncating axis ticks
                HStack {
                    ForEach(["00:00", "06:00", "12:00", "18:00", "23:00"], id: \.self) { label in
                        Text(label)
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.textTertiary)
                        if label != "23:00" {
                            Spacer()
                        }
                    }
                }
            }
        }
        .claudeBarCard()
        .task(id: dataSignature) {
            if reduceMotion {
                barsRevealed = true
                return
            }
            barsRevealed = false
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            barsRevealed = true
        }
    }

    private func dashedGuide(palette: MenuBarPalette) -> some View {
        Rectangle()
            .fill(palette.dividerColor.opacity(0.8))
            .frame(height: 0.75)
    }
}
