import AntigravityCore
import AppKit
import SwiftUI

// MARK: - Shared macOS 26 SwiftUI Visual Primitives (CodexBar Precision + Apple HIG)

struct SwiftUIAvatar: View {
    let email: String
    let tier: SubscriptionTier
    let isRestricted: Bool
    let masked: Bool
    var size: CGFloat = 32

    private var tint: Color {
        if isRestricted { return .red }
        switch tier {
        case .ultra: return .pink
        case .pro: return .indigo
        case .enterprise: return .teal
        case .free: return .secondary
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.88), tint],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: tint.opacity(0.22), radius: 4, y: 1.5)

            if masked {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Text(String(email.prefix(1)).uppercased())
                    .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

struct SwiftUIPillBadge: View {
    let text: String
    let color: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 2.5)
            .background(color.opacity(scheme == .dark ? 0.22 : 0.12), in: Capsule())
            .fixedSize()
    }
}

struct SwiftUIIconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(tint.opacity(scheme == .dark ? 0.22 : 0.13))
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

struct SwiftUIPoolImage: View {
    let pool: AppIconResolver.PoolKind
    var size: CGFloat = 18

    var body: some View {
        if let nsImg = AppIconResolver.poolIcon(pool, size: size) {
            Image(nsImage: nsImg)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: pool.fallbackSymbol)
                .font(.system(size: size * 0.72, weight: .semibold))
                .foregroundStyle(pool == .gemini ? Color.blue : Color.orange)
                .frame(width: size, height: size)
        }
    }
}

// MARK: - Animated Circular Ring Gauge

struct SwiftUIRingGauge: View {
    let progress: Double
    let tint: Color
    var size: CGFloat = 44
    var lineWidth: CGFloat = 4.2
    @Environment(\.colorScheme) private var scheme

    private var clamped: Double { min(max(progress.isFinite ? progress : 0, 0), 1) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    Color.primary.opacity(scheme == .dark ? 0.11 : 0.08),
                    lineWidth: lineWidth
                )

            if clamped > 0.004 {
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        AngularGradient(
                            colors: [tint.opacity(0.68), tint],
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * max(clamped, 0.1))
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(duration: 0.6, bounce: 0.15), value: clamped)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Smooth Mini Wave Sparkline

struct SwiftUIWaveSparkline: View {
    let buckets: [HourlyTelemetryBucket]
    var tint: Color = .orange

    var body: some View {
        GeometryReader { geo in
            let maxVal = max(1, buckets.map(\.totalTokens).max() ?? 1)
            let hasData = (buckets.map(\.totalTokens).max() ?? 0) > 0
            if hasData && buckets.count >= 2 {
                let w = geo.size.width
                let h = geo.size.height
                let step = w / CGFloat(buckets.count - 1)
                let pts: [CGPoint] = buckets.enumerated().map { i, b in
                    let r = CGFloat(b.totalTokens) / CGFloat(maxVal)
                    return CGPoint(x: CGFloat(i) * step, y: max(3, h - 3 - (h - 6) * r))
                }

                let line = Path { p in
                    p.move(to: pts[0])
                    for i in 1..<pts.count {
                        let mid = (pts[i - 1].x + pts[i].x) * 0.5
                        p.addCurve(to: pts[i], control1: CGPoint(x: mid, y: pts[i - 1].y), control2: CGPoint(x: mid, y: pts[i].y))
                    }
                }
                let area = Path { p in
                    p.addPath(line)
                    p.addLine(to: CGPoint(x: pts.last!.x, y: h))
                    p.addLine(to: CGPoint(x: pts.first!.x, y: h))
                    p.closeSubpath()
                }

                ZStack {
                    area.fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                    line.stroke(tint, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            } else {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 2.5)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}

// MARK: - CodexBar Precision Pace Bar (Smooth Animated Gradient + Expected Time Pace Tick)

struct CodexBarPaceBar: View {
    let remainingPercent: Double?
    let expectedRemainingFraction: Double?
    let tint: Color
    var height: CGFloat = 7.5
    @Environment(\.colorScheme) private var scheme

    private var fraction: Double {
        guard let p = remainingPercent, p.isFinite else { return 0 }
        return min(max(p / 100.0, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(scheme == .dark ? 0.11 : 0.08))

                if fraction > 0.004 && w > 0 {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.80), tint],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: min(w, max(height, w * fraction)))
                        .animation(.spring(duration: 0.55, bounce: 0.12), value: fraction)
                }

                if let pace = expectedRemainingFraction, pace > 0.03, pace < 0.97, w > 40 {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(scheme == .dark ? Color.white.opacity(0.88) : Color.black.opacity(0.55))
                        .frame(width: 2, height: height + 1)
                        .offset(x: min(max(w * pace - 1, 2), w - 4))
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - CodexBar Unified Pool Section (Gemini / Claude, 5h & 7d with Time-Pace Readout)

struct CodexBarPoolSectionSwiftUI: View {
    let pool: AppIconResolver.PoolKind
    let poolName: String
    let snapshot: DualPoolWindowSnapshot
    let displayWindow: QuotaDisplayWindow
    let onSelectWindow: (QuotaDisplayWindow) -> Void

    private var baseTint: Color { pool == .gemini ? .blue : .orange }

    private var primaryIsWeekly: Bool {
        switch displayWindow {
        case .fiveHour: return snapshot.fiveHourPercent == nil && snapshot.weeklyPercent != nil
        case .weekly: return snapshot.weeklyPercent != nil
        case .bottleneck:
            guard let f = snapshot.fiveHourPercent, let w = snapshot.weeklyPercent else { return snapshot.weeklyPercent != nil }
            return w < f
        }
    }

    var body: some View {
        let headline = snapshot.percent(for: displayWindow)
        let level = QuotaHealthLevel(percent: headline)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                SwiftUIPoolImage(pool: pool, size: 17)
                Text(poolName)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                Spacer()
                SwiftUIPillBadge(text: level.badgeText, color: colorForLevel(level))
            }

            metricRow(
                title: "5 小时会话额度",
                percent: snapshot.fiveHourPercent,
                resetISO: snapshot.fiveHourResetTime,
                windowSeconds: 5 * 3600,
                isPrimary: !primaryIsWeekly
            ) {
                onSelectWindow(.fiveHour)
            }

            if snapshot.weeklyPercent != nil || displayWindow == .weekly {
                metricRow(
                    title: "7 天周期额度",
                    percent: snapshot.weeklyPercent,
                    resetISO: snapshot.weeklyResetTime,
                    windowSeconds: 7 * 86400,
                    isPrimary: primaryIsWeekly
                ) {
                    onSelectWindow(.weekly)
                }
            }
        }
    }

    private func metricRow(
        title: String,
        percent: Double?,
        resetISO: String?,
        windowSeconds: TimeInterval,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let barColor = semanticTint(percent: percent, base: isPrimary ? baseTint : baseTint.opacity(0.62))
        let expected: Double? = {
            guard let pct = percent, pct < 99.5,
                  let resetDate = AppFormatters.parseISO(resetISO),
                  windowSeconds > 0 else { return nil }
            let rem = resetDate.timeIntervalSinceNow
            guard rem > 0, rem < windowSeconds else { return nil }
            return min(max(rem / windowSeconds, 0), 1)
        }()

        let paceInfo: (text: String, color: Color) = {
            guard let pct = percent else { return ("等待同步", .secondary) }
            if pct >= 99.5 { return ("满额可用", .green) }
            let used = Int(max(0, min(100, 100 - pct)).rounded())
            if let exp = expected {
                let delta = (pct / 100.0) - exp
                if delta < -0.15 { return ("已用 \(used)% · 消耗偏快", .orange) }
                if delta > 0.15 { return ("已用 \(used)% · 余量充裕", .secondary) }
                return ("已用 \(used)% · 节奏平稳", .secondary)
            }
            return ("已用 \(used)%", .secondary)
        }()

        let countdown = AppFormatters.countdown(fromISO: resetISO, remainingPercent: percent)

        return Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(size: 12, weight: isPrimary ? .semibold : .medium))
                        .foregroundStyle(isPrimary ? .primary : .secondary)
                    Spacer()
                    Text(percent.map { "\(AppFormatters.quotaPercent($0)) 剩余" } ?? "暂无数据")
                        .font(.system(size: isPrimary ? 13.5 : 12.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(textColor(for: percent))
                }

                CodexBarPaceBar(
                    remainingPercent: percent,
                    expectedRemainingFraction: expected,
                    tint: barColor,
                    height: isPrimary ? 7.5 : 5.5
                )

                HStack {
                    Text(paceInfo.text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(paceInfo.color)
                    Spacer()
                    Text(countdown.map { $0 == "满额" ? "当前满额" : "\($0) 后重置" } ?? "—")
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(countdown == "满额" ? Color.green : Color.secondary.opacity(0.75))
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isPrimary ? Color.primary.opacity(0.035) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func semanticTint(percent: Double?, base: Color) -> Color {
        guard let p = percent, p.isFinite else { return .secondary.opacity(0.3) }
        if p < 15 { return .red }
        if p < 30 { return .orange }
        return base
    }

    private func textColor(for percent: Double?) -> Color {
        guard let p = percent, p.isFinite else { return .secondary }
        if p < 15 { return .red }
        if p < 30 { return .orange }
        return .primary
    }

    private func colorForLevel(_ level: QuotaHealthLevel) -> Color {
        switch level {
        case .healthy: return .green
        case .warning: return .orange
        case .critical, .depleted: return .red
        case .unknown: return .secondary
        }
    }
}

// MARK: - macOS 26 Surface Card Modifier

struct AppleSurfaceCard: ViewModifier {
    var cornerRadius: CGFloat = 16
    var padding: CGFloat = 15
    var spotlight: Bool = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        spotlight
                            ? Color.accentColor.opacity(scheme == .dark ? 0.12 : 0.06)
                            : (scheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.96))
                    )
                    .shadow(color: scheme == .dark ? .clear : Color.black.opacity(0.045), radius: 8, y: 2)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        spotlight
                            ? Color.accentColor.opacity(scheme == .dark ? 0.30 : 0.18)
                            : (scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.055)),
                        lineWidth: 0.75
                    )
            }
    }
}

extension View {
    func appleSurfaceCard(cornerRadius: CGFloat = 16, padding: CGFloat = 15, spotlight: Bool = false) -> some View {
        modifier(AppleSurfaceCard(cornerRadius: cornerRadius, padding: padding, spotlight: spotlight))
    }
}
