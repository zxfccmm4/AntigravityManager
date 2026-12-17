import AntigravityCore
import AppKit
import SwiftUI

/// Pulse-inspired precision macOS Menu Bar Panel:
/// - Clean adaptive surface (velvety obsidian in Dark, crisp porcelain in Light)
/// - Side-by-side dedicated Gemini & Claude dual-pool cards with prominent 5h & 7d meters + reset countdowns
/// - Tactile LED dot-matrix visualizing 24h activity & live account pool health
/// - 3-column summary stats (`运行宿主`, `今日 Token`, `缓存命中`)
/// - High-density borderless multi-account list with 1-click hot switching
/// - Minimal outlined footer (`打开 Antigravity` + style menu + settings)
struct MenuBarSwiftUIView: View {
    let store: AppStore
    let onOpenMain: () -> Void
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var panelAppeared = false
    @State private var iconBounce = 0

    private var isDark: Bool { scheme == .dark }

    private var panelBackground: Color {
        isDark
            ? Color(red: 0.098, green: 0.102, blue: 0.110)
            : Color(red: 0.962, green: 0.966, blue: 0.973)
    }

    private var cardSurface: Color {
        isDark
            ? Color(red: 0.145, green: 0.150, blue: 0.165)
            : Color.white
    }

    private var panelBorder: Color {
        isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.09)
    }

    private var cardBorder: Color {
        isDark ? Color.white.opacity(0.075) : Color.black.opacity(0.065)
    }

    private var hairline: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
    }

    private var mutedText: Color {
        isDark ? Color(white: 0.56) : Color(white: 0.44)
    }

    private var valueText: Color {
        isDark ? Color(white: 0.65) : Color(white: 0.36)
    }

    private var pulseBlue: Color {
        isDark ? Color(red: 0.24, green: 0.58, blue: 1.00) : Color(red: 0.10, green: 0.46, blue: 0.92)
    }

    private var pulseGreen: Color {
        isDark ? Color(red: 0.22, green: 0.85, blue: 0.40) : Color(red: 0.12, green: 0.68, blue: 0.30)
    }

    private var pulseOrange: Color {
        isDark ? Color(red: 0.99, green: 0.62, blue: 0.14) : Color(red: 0.90, green: 0.48, blue: 0.04)
    }

    private var pulseCyan: Color {
        isDark ? Color(red: 0.30, green: 0.78, blue: 0.98) : Color(red: 0.08, green: 0.56, blue: 0.86)
    }

    private var activeAccount: Account? { store.primaryActiveAccount }

    private var activeGemini: DualPoolWindowSnapshot {
        activeAccount?.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
    }

    private var activeClaude: DualPoolWindowSnapshot {
        activeAccount?.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
    }

    private var healthStatus: (text: String, symbol: String, color: Color) {
        if let acc = activeAccount, acc.isRestricted {
            return (acc.restrictionBadgeText ?? "受限", "exclamationmark.shield.fill", .red)
        }
        let win = store.config.quotaDisplayWindow
        let worst = QuotaHealthLevel.worst(
            [QuotaHealthLevel(percent: activeGemini.percent(for: win)),
             QuotaHealthLevel(percent: activeClaude.percent(for: win))].filter { $0 != .unknown }
        )
        switch worst {
        case .healthy: return ("正常", "checkmark", pulseGreen)
        case .warning: return ("偏低", "exclamationmark.triangle", pulseOrange)
        case .critical, .depleted: return ("紧张", "exclamationmark.circle", .red)
        case .unknown: return ("待同步", "clock", mutedText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top Summary & Separated Gemini / Claude Dual-Pool Band
            VStack(alignment: .leading, spacing: 10) {
                compactHeader
                separatedPoolCards
                ledDotMatrix
                threeColumnMetrics
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)

            // Accounts Section (Scrollable, borderless Pulse "进程" style)
            accountsSectionHeader
                .padding(.horizontal, 14)
                .padding(.bottom, 4)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 1) {
                    let healthy = store.healthyAccountsSorted
                    let restricted = store.restrictedAccountsSorted
                    ForEach(healthy) { acc in
                        PulseAccountRow(
                            account: acc,
                            displayEmail: store.menuBarDisplayEmail(acc.email),
                            isActive: !store.isSplitHostBound && acc.id == activeAccount?.id,
                            displayWindow: store.config.quotaDisplayWindow,
                            geminiTint: pulseBlue,
                            claudeTint: pulseOrange,
                            valueColor: valueText,
                            disabled: store.switchingHost != nil
                        ) {
                            Task { await store.switchAccount(id: acc.id, target: .all) }
                        }
                    }

                    ForEach(restricted) { acc in
                        PulseAccountRow(
                            account: acc,
                            displayEmail: store.menuBarDisplayEmail(acc.email),
                            isActive: false,
                            displayWindow: store.config.quotaDisplayWindow,
                            geminiTint: .red,
                            claudeTint: .red,
                            valueColor: .red.opacity(0.85),
                            disabled: true
                        ) {}
                        .opacity(0.55)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }

            // Minimal Bottom Footer (Exact Pulse Style)
            Rectangle()
                .fill(hairline)
                .frame(height: 0.75)

            footerBar
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .frame(width: 344, height: 596)
        .background(panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(panelBorder, lineWidth: 0.75)
                .allowsHitTesting(false)
        )
        .onAppear {
            panelAppeared = false
            withAnimation(.spring(response: 0.65, dampingFraction: 0.78).delay(0.05)) {
                panelAppeared = true
            }
            iconBounce += 1
        }
        .onDisappear {
            panelAppeared = false
        }
    }

    // MARK: - 1. Compact Header

    private var compactHeader: some View {
        let status = healthStatus
        let emailText = activeAccount.map { store.menuBarDisplayEmail($0.email) } ?? "尚未绑定账号"

        return HStack(alignment: .center, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(status.color.opacity(isDark ? 0.16 : 0.12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(status.color.opacity(0.22), lineWidth: 0.5)
                    )
                Image(systemName: "cpu")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(status.color)
                    .symbolEffect(.bounce.byLayer, value: iconBounce)
            }
            .frame(width: 28, height: 28)
            .scaleEffect(panelAppeared ? 1.0 : 0.76)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(emailText)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Button {
                        store.toggleAccountMasking(showToast: false)
                    } label: {
                        Image(systemName: store.isAccountMasked ? "eye.slash" : "eye")
                            .font(.system(size: 10.5))
                            .foregroundStyle(mutedText.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .help("切换账号隐私打码")
                }

                Text("共 \(store.healthyAccountCount)/\(store.accounts.count) 账号可用 · 状态栏显示 \(store.config.quotaDisplayWindow.shortTag)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(mutedText)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                Image(systemName: status.symbol)
                    .font(.system(size: 9.5, weight: .bold))
                Text(status.text)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(status.color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(status.color.opacity(isDark ? 0.16 : 0.12), in: Capsule())
        }
    }

    // MARK: - 2. Separated Gemini & Claude Dual-Pool Cards (Prominent 5h & 7d)

    private var separatedPoolCards: some View {
        HStack(spacing: 8) {
            poolCard(
                pool: .gemini,
                title: "Gemini",
                primaryTint: pulseBlue,
                weeklyTint: pulseCyan,
                snapshot: activeGemini,
                poolAvg: store.accounts.isEmpty ? nil : store.avgGeminiPercentage
            )

            poolCard(
                pool: .claude,
                title: "Claude",
                primaryTint: pulseOrange,
                weeklyTint: Color(red: 0.92, green: 0.68, blue: 0.24),
                snapshot: activeClaude,
                poolAvg: store.accounts.isEmpty ? nil : store.avgClaudePercentage
            )
        }
    }

    private func poolCard(
        pool: AppIconResolver.PoolKind,
        title: String,
        primaryTint: Color,
        weeklyTint: Color,
        snapshot: DualPoolWindowSnapshot,
        poolAvg: Double?
    ) -> some View {
        let win = store.config.quotaDisplayWindow
        let is5hActive = win == .fiveHour || win == .bottleneck
        let is7dActive = win == .weekly || win == .bottleneck

        return VStack(alignment: .leading, spacing: 9) {
            // Pool Header
            HStack(spacing: 6) {
                SwiftUIPoolImage(pool: pool, size: 15)
                    .scaleEffect(panelAppeared ? 1.0 : 0.72)
                    .opacity(panelAppeared ? 1.0 : 0.0)
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 2)
                if let avg = poolAvg {
                    Text("池均 \(Int(avg.rounded()))%")
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(mutedText)
                }
            }

            // 5h Window (Most Prominent)
            windowMeterBlock(
                tag: "5h",
                percent: snapshot.fiveHourPercent,
                resetISO: snapshot.fiveHourResetTime,
                barTint: semanticBarColor(snapshot.fiveHourPercent, base: primaryTint),
                tagTint: primaryTint,
                isHighlighted: is5hActive,
                valueFontSize: 17,
                barHeight: 5
            ) {
                store.updateConfig { $0.quotaDisplayWindow = .fiveHour }
            }

            // 7d Window (Distinct & Clear)
            windowMeterBlock(
                tag: "7d",
                percent: snapshot.weeklyPercent,
                resetISO: snapshot.weeklyResetTime,
                barTint: semanticBarColor(snapshot.weeklyPercent, base: weeklyTint),
                tagTint: weeklyTint,
                isHighlighted: is7dActive,
                valueFontSize: 15.5,
                barHeight: 4.5
            ) {
                store.updateConfig { $0.quotaDisplayWindow = .weekly }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.75)
        )
    }

    private func windowMeterBlock(
        tag: String,
        percent: Double?,
        resetISO: String?,
        barTint: Color,
        tagTint: Color,
        isHighlighted: Bool,
        valueFontSize: CGFloat,
        barHeight: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        let cd = AppFormatters.countdown(fromISO: resetISO, remainingPercent: percent)
        let isFull = (percent ?? 0) >= 99.5
        let fraction = min(max((percent ?? 0) / 100.0, 0), 1)

        return Button(action: action) {
            VStack(alignment: .leading, spacing: 4.5) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(tag)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(isHighlighted ? .white : tagTint)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(isHighlighted ? tagTint : tagTint.opacity(isDark ? 0.18 : 0.12))
                        )

                    Text(percent.map { "\(Int($0.rounded()))%" } ?? "—")
                        .font(.system(size: valueFontSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(semanticTextColor(percent))

                    Spacer(minLength: 2)

                    Text(cd ?? "—")
                        .font(.system(size: 10, weight: isFull ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isFull ? pulseGreen : mutedText)
                        .lineLimit(1)
                }

                GeometryReader { geo in
                    let activeFraction = panelAppeared ? fraction : 0
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.08))
                        if activeFraction > 0.005 {
                            Capsule()
                                .fill(barTint)
                                .frame(width: max(barHeight, geo.size.width * activeFraction))
                        }
                    }
                }
                .frame(height: barHeight)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("点击将顶部状态栏主周期切换为 \(tag)")
    }

    private func semanticBarColor(_ pct: Double?, base: Color) -> Color {
        guard let p = pct else { return mutedText.opacity(0.3) }
        if p < 15 { return .red }
        if p < 30 { return pulseOrange }
        return base
    }

    private func semanticTextColor(_ pct: Double?) -> Color {
        guard let p = pct else { return mutedText }
        if p < 15 { return .red }
        if p < 30 { return pulseOrange }
        return .primary
    }

    // MARK: - 3. Tactile LED Dot-Matrix (24h Telemetry + Account Pool Quotas)

    private var ledDotMatrix: some View {
        let cols = 34
        let rows = 5
        let healthy = store.healthyAccountsSorted
        let buckets = store.todayTelemetry.hourlyBuckets
        let maxTok = max(1, buckets.map(\.totalTokens).max() ?? 1)

        return ZStack {
            // Layer 1: Always-visible subtle dim dot grid
            Canvas { ctx, size in
                let spacingX = size.width / CGFloat(cols)
                let spacingY = size.height / CGFloat(rows)
                let dotDiameter = min(spacingX, spacingY) * 0.56
                let dimDot = isDark ? pulseGreen.opacity(0.14) : Color.black.opacity(0.075)

                for c in 0..<cols {
                    for r in 0..<rows {
                        let cx = CGFloat(c) * spacingX + (spacingX - dotDiameter) / 2.0
                        let cy = CGFloat(r) * spacingY + (spacingY - dotDiameter) / 2.0
                        ctx.fill(Path(ellipseIn: CGRect(x: cx, y: cy, width: dotDiameter, height: dotDiameter)), with: .color(dimDot))
                    }
                }
            }

            // Layer 2: Lit dots sweeping upward & rightward on open
            Canvas { ctx, size in
                let spacingX = size.width / CGFloat(cols)
                let spacingY = size.height / CGFloat(rows)
                let dotDiameter = min(spacingX, spacingY) * 0.56

                for c in 0..<cols {
                    let fillRows: Int
                    let colColor: Color

                    if c < 24 {
                        let tok = c < buckets.count ? buckets[c].totalTokens : 0
                        if tok == 0 {
                            fillRows = 0
                            colColor = pulseGreen
                        } else {
                            fillRows = max(1, Int((Double(tok) / Double(maxTok) * Double(rows)).rounded()))
                            colColor = pulseBlue
                        }
                    } else {
                        let accIdx = c - 24
                        if accIdx < healthy.count {
                            let acc = healthy[accIdx]
                            let g = acc.quota?.geminiPercentage(for: store.config.quotaDisplayWindow) ?? 0
                            let cl = acc.quota?.claudePercentage(for: store.config.quotaDisplayWindow) ?? 0
                            let avg = (g + cl) / 2.0
                            fillRows = max(1, Int((avg / 100.0 * Double(rows)).rounded()))
                            colColor = avg < 20 ? .red : (avg < 50 ? pulseOrange : pulseGreen)
                        } else {
                            fillRows = 0
                            colColor = pulseGreen
                        }
                    }

                    for r in 0..<rows {
                        let rowFromBottom = (rows - 1) - r
                        guard rowFromBottom < fillRows else { continue }
                        let cx = CGFloat(c) * spacingX + (spacingX - dotDiameter) / 2.0
                        let cy = CGFloat(r) * spacingY + (spacingY - dotDiameter) / 2.0
                        let rect = CGRect(x: cx, y: cy, width: dotDiameter, height: dotDiameter)
                        let dotColor = (c >= 24 && rowFromBottom == 0) ? pulseOrange : colColor
                        ctx.fill(Path(ellipseIn: rect), with: .color(dotColor))
                    }
                }
            }
            .mask {
                GeometryReader { geo in
                    Rectangle()
                        .frame(
                            width: geo.size.width * (panelAppeared ? 1.0 : 0.0),
                            height: geo.size.height * (panelAppeared ? 1.0 : 0.0)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
        }
        .frame(height: 36)
    }

    // MARK: - 4. Three-Column Compact Stats Strip

    private var threeColumnMetrics: some View {
        let t = store.todayTelemetry
        return HStack(spacing: 0) {
            metricCol(title: "运行宿主", value: "\(store.runningHostsCount)/\(TargetHost.individualHosts.count)")
            metricCol(title: "今日 Token", value: AppFormatters.compactCount(t.totalTokens))
            metricCol(title: "缓存命中", value: "\(Int(t.cacheHitRate.rounded()))%")
        }
    }

    private func metricCol(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(mutedText)
            Text(value)
                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 5. Accounts Section Header

    private var accountsSectionHeader: some View {
        HStack {
            Text("账号")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(mutedText)
            Spacer()

            Button {
                Task { await store.smartSwitch(target: .all) }
            } label: {
                Text(store.switchingHost != nil ? "切号中…" : "一键热切")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(store.recommendation == nil ? mutedText.opacity(0.5) : pulseGreen)
            }
            .buttonStyle(.plain)
            .disabled(store.recommendation == nil || store.switchingHost != nil)

            Text("·")
                .font(.system(size: 11))
                .foregroundStyle(mutedText.opacity(0.5))

            Button {
                Task { await store.refreshAllQuotas() }
            } label: {
                Text(store.isRefreshingAll ? "同步中…" : "刷新")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(mutedText)
            }
            .buttonStyle(.plain)
            .disabled(store.isRefreshingAll)
        }
    }

    // MARK: - 6. Minimal Pulse Footer Bar

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button(action: onOpenMain) {
                Text("打开 Antigravity")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .frame(height: 31)
                    .background(
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .fill(isDark ? Color.white.opacity(0.03) : Color.white.opacity(0.85))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .strokeBorder(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.13), lineWidth: 0.85)
                    )
            }
            .buttonStyle(.plain)

            Spacer()

            Menu {
                Section("余量显示周期") {
                    ForEach(QuotaDisplayWindow.allCases) { w in
                        Button {
                            store.updateConfig { $0.quotaDisplayWindow = w }
                        } label: {
                            if w == store.config.quotaDisplayWindow {
                                Label(w.displayName, systemImage: "checkmark")
                            } else {
                                Text(w.displayName)
                            }
                        }
                    }
                }
                Section("状态栏样式（共 \(MenuBarIconStyle.allCases.count) 种）") {
                    ForEach(MenuBarIconStyle.allCases) { s in
                        Button {
                            store.updateConfig { $0.menuBarIconStyle = s }
                        } label: {
                            if s == store.config.menuBarIconStyle {
                                Label(s.displayName, systemImage: "checkmark")
                            } else {
                                Text(s.displayName)
                            }
                        }
                    }
                }
                Divider()
                Button("退出 Antigravity Manager", role: .destructive, action: onQuit)
            } label: {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(mutedText)
                    .frame(width: 28, height: 28)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("切换显示周期与状态栏样式")

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(mutedText)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("设置与诊断")
        }
    }
}

// MARK: - Pulse-Style Clean Borderless Account Row

private struct PulseAccountRow: View {
    let account: Account
    let displayEmail: String
    let isActive: Bool
    let displayWindow: QuotaDisplayWindow
    let geminiTint: Color
    let claudeTint: Color
    let valueColor: Color
    let disabled: Bool
    let onSelect: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var scheme
    @State private var panelAppeared = false
    @State private var iconBounce = 0

    var body: some View {
        let gs = account.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cs = account.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
        let gVal = gs.percent(for: displayWindow)
        let cVal = cs.percent(for: displayWindow)

        Button(action: onSelect) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.20)
                                : (scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                        )
                    if isActive {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color.accentColor)
                    } else {
                        Text(String(account.email.prefix(1)).uppercased())
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 19, height: 19)

                Text(displayEmail)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 6)

                HStack(spacing: 8) {
                    poolMiniBadge(prefix: "G", pct: gVal, baseTint: geminiTint)
                    poolMiniBadge(prefix: "C", pct: cVal, baseTint: claudeTint)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 29)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isHovered && !disabled
                            ? Color.primary.opacity(scheme == .dark ? 0.08 : 0.05)
                            : Color.clear
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { isHovered = $0 }
        .help("\(displayEmail) (\(account.tier.rawValue))\nGemini 5h \(AppFormatters.quotaPercent(gs.fiveHourPercent)) / 7d \(AppFormatters.quotaPercent(gs.weeklyPercent))\nClaude 5h \(AppFormatters.quotaPercent(cs.fiveHourPercent)) / 7d \(AppFormatters.quotaPercent(cs.weeklyPercent))")
    }

    private func poolMiniBadge(prefix: String, pct: Double?, baseTint: Color) -> some View {
        let color: Color = {
            if account.isRestricted { return .red }
            guard let p = pct else { return valueColor }
            if p < 15 { return .red }
            if p < 30 { return .orange }
            return baseTint
        }()

        return HStack(spacing: 2.5) {
            Text(prefix)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(color.opacity(0.85))
            Text(AppFormatters.quotaPercent(pct))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(pct.map { $0 < 30 ? color : valueColor } ?? valueColor)
        }
        .frame(width: 48, alignment: .trailing)
    }
}
