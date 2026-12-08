import AntigravityCore
import SwiftUI

// MARK: - Zero-GeometryReader Precision Progress Bar (Flat Crisp Fill, Locked 120fps)

private struct PrecisionBarFillShape: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(progress, 0), 1)
        guard clamped > 0.001, rect.width > 0, rect.height > 0 else {
            return Path()
        }
        let fillW = max(rect.height, rect.width * clamped)
        let fillRect = CGRect(x: rect.minX, y: rect.minY, width: min(rect.width, fillW), height: rect.height)
        return Path(roundedRect: fillRect, cornerRadius: rect.height / 2)
    }
}

struct PrecisionProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 4.5
    var animateOnAppear: Bool = true
    var animationDelay: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        let displayed = (appeared || !animateOnAppear || reduceMotion) ? clamped : 0

        ZStack(alignment: .leading) {
            Capsule()
                .fill(AppleTokens.elevatedSurface)
            PrecisionBarFillShape(progress: displayed)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.84), tint],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
        }
        .frame(height: height)
        .animation(
            reduceMotion ? nil : .spring(duration: 0.56, bounce: 0.12),
            value: displayed
        )
        .onAppear {
            guard animateOnAppear, !appeared else { return }
            if reduceMotion {
                appeared = true
            } else if animationDelay > 0 {
                withAnimation(.spring(duration: 0.58, bounce: 0.12).delay(animationDelay)) {
                    appeared = true
                }
            } else {
                withAnimation(.spring(duration: 0.56, bounce: 0.12)) {
                    appeared = true
                }
            }
        }
    }
}

// MARK: - Animated Circular Quota Ring Gauge (Dashboard & Telemetry)

struct AnimatedQuotaRingView: View {
    let progress: Double
    let tint: Color
    var size: CGFloat = 38
    var lineWidth: CGFloat = 4.2
    var showGlow: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var appeared = false

    private var clamped: Double {
        min(max(progress.isFinite ? progress : 0, 0), 1)
    }

    var body: some View {
        let displayed = (appeared || reduceMotion) ? clamped : 0

        ZStack {
            Circle()
                .stroke(
                    Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.08),
                    lineWidth: lineWidth
                )

            if displayed > 0.004 {
                Circle()
                    .trim(from: 0, to: displayed)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [tint.opacity(0.62), tint, tint]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * max(displayed, 0.08))
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(
                        color: showGlow ? tint.opacity(colorScheme == .dark ? 0.38 : 0.22) : .clear,
                        radius: 4,
                        y: 1
                    )
            }
        }
        .frame(width: size, height: size)
        .animation(
            reduceMotion ? nil : .spring(duration: 0.72, bounce: 0.16),
            value: displayed
        )
        .onAppear {
            guard !appeared else { return }
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(duration: 0.75, bounce: 0.16).delay(0.06)) {
                    appeared = true
                }
            }
        }
    }
}

// MARK: - Animated Compact 24h Smooth Wave Sparkline (Dashboard KPI)

struct MiniTelemetryWaveSparkline: View {
    let buckets: [HourlyTelemetryBucket]
    var tint: Color = AppleTokens.geminiTint
    var height: CGFloat = 24

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawProgress: CGFloat = 0
    @State private var peakPulse = false

    private var normalizedValues: [Double] {
        let maxVal = max(1, buckets.map(\.totalTokens).max() ?? 1)
        return buckets.map { Double($0.totalTokens) / Double(maxVal) }
    }

    private var peakIndex: Int? {
        guard let maxBucket = buckets.max(by: { $0.totalTokens < $1.totalTokens }),
              maxBucket.totalTokens > 0,
              let idx = buckets.firstIndex(where: { $0.hour == maxBucket.hour }) else {
            return nil
        }
        return idx
    }

    private var dataSignature: UInt64 {
        buckets.reduce(0) { $0 &+ $1.totalTokens &* UInt64($1.hour + 1) }
    }

    var body: some View {
        let values = normalizedValues
        let hasData = peakIndex != nil

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts = samplePoints(values: values, width: w, height: h)

            ZStack {
                if hasData && pts.count >= 2 {
                    smoothAreaPath(points: pts, baselineY: h)
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.28), tint.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .mask(
                            Rectangle()
                                .scaleEffect(x: reduceMotion ? 1 : drawProgress, y: 1, anchor: .leading)
                        )

                    smoothLinePath(points: pts)
                        .trim(from: 0, to: reduceMotion ? 1 : drawProgress)
                        .stroke(
                            LinearGradient(
                                colors: [tint.opacity(0.65), tint],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
                        )

                    if let peakIdx = peakIndex, peakIdx < pts.count {
                        let p = pts[peakIdx]
                        ZStack {
                            if !reduceMotion {
                                Circle()
                                    .fill(tint.opacity(peakPulse ? 0.0 : 0.35))
                                    .frame(width: 11, height: 11)
                                    .scaleEffect(peakPulse ? 1.5 : 0.7)
                            }
                            Circle()
                                .fill(tint)
                                .frame(width: 4.5, height: 4.5)
                        }
                        .position(p)
                        .opacity(reduceMotion ? 1 : (drawProgress > 0.75 ? 1 : 0))
                    }
                } else {
                    Capsule()
                        .fill(AppleTokens.elevatedSurface)
                        .frame(height: 2)
                        .position(x: w / 2, y: h - 2)
                }
            }
        }
        .frame(height: height)
        .task(id: dataSignature) {
            if reduceMotion {
                drawProgress = 1
                return
            }
            drawProgress = 0
            peakPulse = false
            withAnimation(.easeOut(duration: 0.72).delay(0.08)) {
                drawProgress = 1
            }
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                peakPulse = true
            }
        }
    }

    private func samplePoints(values: [Double], width: CGFloat, height: CGFloat) -> [CGPoint] {
        guard values.count >= 2, width > 0, height > 0 else { return [] }
        let padTop: CGFloat = 3
        let padBottom: CGFloat = 2
        let usableH = max(1, height - padTop - padBottom)
        let stepX = width / CGFloat(values.count - 1)
        return values.enumerated().map { idx, v in
            CGPoint(
                x: CGFloat(idx) * stepX,
                y: padTop + usableH * (1 - CGFloat(v))
            )
        }
    }

    private func smoothLinePath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for i in 1..<points.count {
            let prev = points[i - 1]
            let curr = points[i]
            let midX = (prev.x + curr.x) * 0.5
            path.addCurve(
                to: curr,
                control1: CGPoint(x: midX, y: prev.y),
                control2: CGPoint(x: midX, y: curr.y)
            )
        }
        return path
    }

    private func smoothAreaPath(points: [CGPoint], baselineY: CGFloat) -> Path {
        var path = smoothLinePath(points: points)
        guard let first = points.first, let last = points.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: baselineY))
        path.addLine(to: CGPoint(x: first.x, y: baselineY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Clean Frameless Dual-Track Pool Readout (Overview / Inspector / Menu Bar)

struct DualTrackPoolView: View {
    let pool: ModelPoolIconView.Pool
    let poolName: String
    let tint: Color
    let snapshot: DualPoolWindowSnapshot
    var compact: Bool = false
    var displayWindow: QuotaDisplayWindow = .fiveHour

    var body: some View {
        let fivePct = snapshot.fiveHourPercent
        let weekPct = snapshot.weeklyPercent
        let headlinePct = snapshot.percent(for: displayWindow)
        let emphasizeWeekly = displayWindow == .weekly
        let fiveColor = AppleTokens.poolBarColor(percent: fivePct, poolTint: emphasizeWeekly ? tint.opacity(0.55) : tint)
        let weekColor = AppleTokens.poolBarColor(percent: weekPct, poolTint: emphasizeWeekly ? tint : tint.opacity(0.55))

        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                ModelPoolIconView(pool: pool, size: compact ? 15 : 17)
                    .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + 4 }
                Text(poolName)
                    .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                if let headline = headlinePct {
                    Text(AppFormatters.quotaPercent(headline))
                        .font(compact ? .subheadline.weight(.semibold) : .headline)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(AppleTokens.quotaTextColor(for: headline))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text("—")
                        .font(compact ? .subheadline.weight(.semibold) : .headline)
                        .foregroundStyle(.tertiary)
                }
            }

            trackRow(
                tag: "5h",
                percent: fivePct,
                resetISO: snapshot.fiveHourResetTime,
                barColor: fiveColor,
                barHeight: emphasizeWeekly ? (compact ? 3 : 3.5) : (compact ? 4 : 5),
                highlighted: displayWindow == .fiveHour
            )

            trackRow(
                tag: "7d",
                percent: weekPct,
                resetISO: snapshot.weeklyResetTime,
                barColor: weekColor,
                barHeight: emphasizeWeekly ? (compact ? 4 : 5) : (compact ? 3 : 3.5),
                highlighted: displayWindow == .weekly
            )
        }
    }

    private func trackRow(
        tag: String,
        percent: Double?,
        resetISO: String?,
        barColor: Color,
        barHeight: CGFloat,
        highlighted: Bool = false
    ) -> some View {
        HStack(spacing: 8) {
            Text(tag)
                .font(.caption2.weight(highlighted ? .bold : .medium).monospaced())
                .foregroundStyle(highlighted ? .primary : .secondary)
                .frame(width: 18, alignment: .leading)

            PrecisionProgressBar(
                progress: (percent ?? 0) / 100.0,
                tint: barColor,
                height: barHeight
            )

            Text(AppFormatters.quotaPercent(percent))
                .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(AppleTokens.quotaTextColor(for: percent))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 38, alignment: .trailing)

            Text(AppFormatters.countdown(fromISO: resetISO, remainingPercent: percent) ?? "—")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: compact ? 38 : 46, alignment: .trailing)
        }
    }
}

// MARK: - High-Density Tabular Dual-Track Cell (For Accounts Master-Detail Rows)

struct TabularDualTrackCell: View {
    let snapshot: DualPoolWindowSnapshot
    let tint: Color
    var narrow: Bool = false
    var displayWindow: QuotaDisplayWindow = .fiveHour

    var body: some View {
        let fivePct = snapshot.fiveHourPercent
        let weekPct = snapshot.weeklyPercent
        let primaryWeekly = displayWindow == .weekly
        let primaryPct = primaryWeekly ? (weekPct ?? fivePct) : (fivePct ?? weekPct)
        let primaryReset = primaryWeekly
            ? (weekPct != nil ? snapshot.weeklyResetTime : snapshot.fiveHourResetTime)
            : (fivePct != nil ? snapshot.fiveHourResetTime : snapshot.weeklyResetTime)
        let secondaryTag = primaryWeekly ? "5h" : "7d"
        let secondaryPct = primaryWeekly ? fivePct : weekPct
        let primaryColor = AppleTokens.poolBarColor(percent: primaryPct, poolTint: tint)
        let secondaryColor = AppleTokens.poolBarColor(percent: secondaryPct, poolTint: tint.opacity(0.45))

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(AppFormatters.quotaPercent(primaryPct))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(AppleTokens.quotaTextColor(for: primaryPct))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if !narrow, let cd = AppFormatters.countdown(fromISO: primaryReset, remainingPercent: primaryPct) {
                    Text(cd)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                Text("\(secondaryTag) \(AppFormatters.quotaPercent(secondaryPct))")
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            VStack(spacing: 2) {
                PrecisionProgressBar(progress: (primaryPct ?? 0) / 100.0, tint: primaryColor, height: 3.5)
                if !narrow {
                    PrecisionProgressBar(progress: (secondaryPct ?? 0) / 100.0, tint: secondaryColor, height: 2)
                }
            }
        }
    }
}
