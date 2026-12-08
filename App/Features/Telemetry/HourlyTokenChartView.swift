import AntigravityCore
import SwiftUI

/// Interactive 24-Hour Token Telemetry Chart supporting three animated visual modes:
/// - Bar: staggered wave spring-up bars with peak glow beacon & floating hover callout
/// - Area: smooth Bezier curve with animated stroke draw-in, gradient area fill & continuous scrubber
/// - Stacked: animated cache-reuse vs active-token stacked bars
struct HourlyTokenChartView: View {
    enum ChartMode: String, CaseIterable, Identifiable {
        case bar = "柱状图"
        case area = "趋势曲线"
        case stacked = "缓存堆叠"

        var id: String { rawValue }

        var symbolName: String {
            switch self {
            case .bar: return "chart.bar.fill"
            case .area: return "waveform.path.ecg"
            case .stacked: return "square.stack.3d.up.fill"
            }
        }
    }

    let buckets: [HourlyTelemetryBucket]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var chartMode: ChartMode = .bar
    @State private var focusedHour: Int?
    @State private var barsRevealed = false
    @State private var curveProgress: CGFloat = 0
    @State private var peakPulse = false

    private let maxBarHeight: CGFloat = 152

    private var peakBucket: HourlyTelemetryBucket? {
        guard let peak = buckets.max(by: { $0.totalTokens < $1.totalTokens }), peak.totalTokens > 0 else {
            return nil
        }
        return peak
    }

    private var peakHour: Int? {
        peakBucket?.hour
    }

    private var maxTokens: UInt64 {
        max(1, buckets.map(\.totalTokens).max() ?? 1)
    }

    private var dataSignature: UInt64 {
        buckets.reduce(0) { $0 &+ $1.totalTokens &* UInt64($1.hour + 1) &+ $1.cacheTokens }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar

            Group {
                switch chartMode {
                case .bar:
                    barChartStage
                case .area:
                    areaCurveStage
                case .stacked:
                    stackedBarStage
                }
            }
            .id(chartMode)
            .transition(.opacity.combined(with: .scale(scale: 0.99)))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: chartMode)
        }
        .task(id: "\(dataSignature)-\(chartMode.rawValue)") {
            await replayEntranceAnimation()
        }
    }

    // MARK: - Header & Mode Controls

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                StatusDot(
                    color: focusedHour != nil ? AppleTokens.geminiTint : (peakHour != nil ? AppleTokens.healthy : Color.secondary.opacity(0.4)),
                    size: 6
                )
                Text(calloutSummary)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(AppleTokens.elevatedSurface, in: Capsule())

            Spacer(minLength: 8)

            legendStrip

            Picker("", selection: $chartMode) {
                ForEach(ChartMode.allCases) { mode in
                    Image(systemName: mode.symbolName)
                        .help(mode.rawValue)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 106)
        }
    }

    @ViewBuilder
    private var legendStrip: some View {
        HStack(spacing: 10) {
            switch chartMode {
            case .bar:
                legendItem(color: AppleTokens.geminiTint, label: "峰值 / 焦点")
                legendItem(color: Color.primary.opacity(0.22), label: "常规时段")
            case .area:
                legendItem(color: AppleTokens.geminiTint, label: "总用量趋势")
                legendItem(color: AppleTokens.healthy, label: "缓存复用")
            case .stacked:
                legendItem(color: AppleTokens.geminiTint, label: "新增 Token")
                legendItem(color: AppleTokens.healthy, label: "缓存复用")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
        }
    }

    // MARK: - Mode 1: Staggered Wave Bar Chart

    private var barChartStage: some View {
        HStack(alignment: .bottom, spacing: 8) {
            yAxisLabels

            ZStack(alignment: .bottom) {
                horizontalReferenceGuides

                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(buckets) { bucket in
                        let isFocused = focusedHour == bucket.hour
                        let isPeak = peakHour == bucket.hour
                        let isHighlighted = isFocused || (focusedHour == nil && isPeak)
                        let isDimmed = focusedHour != nil && !isFocused
                        let totalRatio = Double(bucket.totalTokens) / Double(maxTokens)
                        let targetHeight: CGFloat = bucket.totalTokens > 0 ? max(6, maxBarHeight * totalRatio) : 3
                        let displayedHeight: CGFloat = (barsRevealed || reduceMotion) ? targetHeight : 3

                        VStack(spacing: 6) {
                            ZStack(alignment: .bottom) {
                                // Subtle hover column guide
                                if isFocused {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(AppleTokens.geminiTint.opacity(colorScheme == .dark ? 0.12 : 0.08))
                                        .frame(height: maxBarHeight)
                                        .transition(.opacity)
                                }

                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                                    .frame(height: maxBarHeight)

                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(barGradient(for: bucket, isHighlighted: isHighlighted))
                                    .frame(height: displayedHeight)
                                    .shadow(
                                        color: isHighlighted && bucket.totalTokens > 0
                                            ? AppleTokens.geminiTint.opacity(colorScheme == .dark ? 0.42 : 0.25)
                                            : .clear,
                                        radius: isFocused ? 8 : 5,
                                        y: 2
                                    )
                                    .scaleEffect(x: isFocused ? 1.12 : 1.0, y: isFocused ? 1.02 : 1.0, anchor: .bottom)
                                    .animation(
                                        reduceMotion
                                            ? nil
                                            : .spring(duration: 0.52, bounce: 0.20).delay(barsRevealed ? Double(bucket.hour) * 0.014 : 0),
                                        value: barsRevealed
                                    )
                            }
                            .frame(maxWidth: 22)
                            .overlay(alignment: .top) {
                                if isFocused && bucket.totalTokens > 0 {
                                    floatingValueBadge(AppFormatters.compactCount(bucket.totalTokens), tint: AppleTokens.geminiTint)
                                        .offset(y: max(0, maxBarHeight - displayedHeight - 24))
                                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                                } else if isHighlighted && isPeak && focusedHour == nil {
                                    peakBeaconDot
                                        .offset(y: max(0, maxBarHeight - displayedHeight - 13))
                                        .opacity((barsRevealed || reduceMotion) ? 1 : 0)
                                }
                            }

                            Text(bucket.hour % 6 == 0 || isFocused ? String(format: "%02d", bucket.hour) : " ")
                                .font(.caption2.weight(isHighlighted ? .semibold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(isHighlighted ? .primary : .tertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .zIndex(isFocused ? 10 : 0)
                        .opacity(isDimmed ? 0.40 : 1.0)
                        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.10), value: focusedHour)
                        .contentShape(Rectangle())
                        .onHover { hovering in
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.12)) {
                                if hovering {
                                    focusedHour = bucket.hour
                                } else if focusedHour == bucket.hour {
                                    focusedHour = nil
                                }
                            }
                        }
                        .onTapGesture {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.12)) {
                                focusedHour = (focusedHour == bucket.hour) ? nil : bucket.hour
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Mode 2: Smooth Animated Area Wave with Continuous Scrubbing

    private var areaCurveStage: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                yAxisLabels

                GeometryReader { geo in
                    let w = geo.size.width
                    let h = maxBarHeight
                    let totalPoints = curvePoints(for: buckets.map(\.totalTokens), width: w, height: h)
                    let cachePoints = curvePoints(for: buckets.map(\.cacheTokens), width: w, height: h)
                    let activeHour = focusedHour ?? peakHour

                    ZStack(alignment: .topLeading) {
                        horizontalReferenceGuides

                        if peakBucket != nil && totalPoints.count >= 2 {
                            // Total Tokens translucent area fill
                            smoothAreaPath(points: totalPoints, baselineY: h)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            AppleTokens.geminiTint.opacity(colorScheme == .dark ? 0.34 : 0.24),
                                            AppleTokens.geminiTint.opacity(0.02)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .mask(
                                    Rectangle()
                                        .scaleEffect(x: reduceMotion ? 1 : curveProgress, y: 1, anchor: .leading)
                                )

                            // Cache reuse area fill
                            smoothAreaPath(points: cachePoints, baselineY: h)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            AppleTokens.healthy.opacity(colorScheme == .dark ? 0.22 : 0.16),
                                            AppleTokens.healthy.opacity(0.01)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .mask(
                                    Rectangle()
                                        .scaleEffect(x: reduceMotion ? 1 : curveProgress, y: 1, anchor: .leading)
                                )

                            // Cache reuse line
                            smoothLinePath(points: cachePoints)
                                .trim(from: 0, to: reduceMotion ? 1 : curveProgress)
                                .stroke(
                                    AppleTokens.healthy.opacity(0.85),
                                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round, dash: [4, 3])
                                )

                            // Primary Total Tokens luminous spline
                            smoothLinePath(points: totalPoints)
                                .trim(from: 0, to: reduceMotion ? 1 : curveProgress)
                                .stroke(
                                    LinearGradient(
                                        colors: [AppleTokens.geminiTint.opacity(0.75), AppleTokens.geminiTint, Color.cyan],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ),
                                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                                )
                                .shadow(color: AppleTokens.geminiTint.opacity(0.32), radius: 5, y: 2)

                            // Interactive scrubber vertical rule & glowing point
                            if let hour = activeHour, hour >= 0, hour < totalPoints.count {
                                let pt = totalPoints[hour]
                                let bucket = buckets[hour]

                                Path { p in
                                    p.move(to: CGPoint(x: pt.x, y: 4))
                                    p.addLine(to: CGPoint(x: pt.x, y: h))
                                }
                                .stroke(
                                    AppleTokens.geminiTint.opacity(focusedHour != nil ? 0.55 : 0.28),
                                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                                )

                                ZStack {
                                    Circle()
                                        .fill(AppleTokens.geminiTint.opacity(0.22))
                                        .frame(width: focusedHour != nil ? 18 : 14, height: focusedHour != nil ? 18 : 14)
                                    Circle()
                                        .fill(AppleTokens.surfaceBackground)
                                        .frame(width: 9, height: 9)
                                    Circle()
                                        .fill(AppleTokens.geminiTint)
                                        .frame(width: 6, height: 6)
                                }
                                .position(pt)
                                .opacity(reduceMotion ? 1 : (curveProgress > 0.7 ? 1 : 0))

                                if focusedHour != nil {
                                    let clampedX = min(max(pt.x, 38), max(38, w - 38))
                                    let badgeY = max(14, pt.y - 22)
                                    floatingValueBadge(
                                        String(format: "%02d时 · %@", hour, AppFormatters.compactCount(bucket.totalTokens)),
                                        tint: AppleTokens.geminiTint
                                    )
                                    .position(x: clampedX, y: badgeY)
                                }
                            }
                        } else {
                            Text("当前时段暂无本地遥测数据")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(height: h)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            guard !buckets.isEmpty, w > 0 else { return }
                            let idx = Int(round((location.x / w) * CGFloat(buckets.count - 1)))
                            let clamped = min(max(idx, 0), buckets.count - 1)
                            if focusedHour != clamped {
                                withAnimation(reduceMotion ? nil : .spring(duration: 0.16, bounce: 0.08)) {
                                    focusedHour = clamped
                                }
                            }
                        case .ended:
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                                focusedHour = nil
                            }
                        }
                    }
                }
                .frame(height: maxBarHeight)
            }

            HStack {
                Spacer().frame(width: 44)
                ForEach(["00:00", "06:00", "12:00", "18:00", "23:00"], id: \.self) { label in
                    Text(label)
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                    if label != "23:00" {
                        Spacer()
                    }
                }
            }
        }
    }

    // MARK: - Mode 3: Animated Cache vs Fresh Stacked Bars

    private var stackedBarStage: some View {
        HStack(alignment: .bottom, spacing: 8) {
            yAxisLabels

            ZStack(alignment: .bottom) {
                horizontalReferenceGuides

                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(buckets) { bucket in
                        let isFocused = focusedHour == bucket.hour
                        let isDimmed = focusedHour != nil && !isFocused
                        let totalRatio = Double(bucket.totalTokens) / Double(maxTokens)
                        let totalH: CGFloat = bucket.totalTokens > 0 ? max(6, maxBarHeight * totalRatio) : 3
                        let cacheShare = bucket.totalTokens > 0
                            ? min(1.0, Double(bucket.cacheTokens) / Double(bucket.totalTokens))
                            : 0
                        let displayedTotalH: CGFloat = (barsRevealed || reduceMotion) ? totalH : 3
                        let cacheH: CGFloat = bucket.totalTokens > 0 ? displayedTotalH * CGFloat(cacheShare) : 0
                        let freshH: CGFloat = max(0, displayedTotalH - cacheH)

                        VStack(spacing: 6) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                                    .frame(height: maxBarHeight)

                                if bucket.totalTokens > 0 {
                                    VStack(spacing: 1) {
                                        if freshH > 0.5 {
                                            Rectangle()
                                                .fill(
                                                    LinearGradient(
                                                        colors: [AppleTokens.geminiTint, AppleTokens.geminiTint.opacity(0.78)],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    )
                                                )
                                                .frame(height: freshH)
                                        }
                                        if cacheH > 0.5 {
                                            Rectangle()
                                                .fill(
                                                    LinearGradient(
                                                        colors: [AppleTokens.healthy, AppleTokens.healthy.opacity(0.75)],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    )
                                                )
                                                .frame(height: cacheH)
                                        }
                                    }
                                    .frame(height: displayedTotalH)
                                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                    .scaleEffect(x: isFocused ? 1.12 : 1.0, y: 1.0, anchor: .bottom)
                                    .animation(
                                        reduceMotion
                                            ? nil
                                            : .spring(duration: 0.52, bounce: 0.18).delay(barsRevealed ? Double(bucket.hour) * 0.014 : 0),
                                        value: barsRevealed
                                    )
                                } else {
                                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                        .frame(height: 3)
                                }
                            }
                            .frame(maxWidth: 22)

                            Text(bucket.hour % 6 == 0 || isFocused ? String(format: "%02d", bucket.hour) : " ")
                                .font(.caption2.weight(isFocused ? .semibold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(isFocused ? .primary : .tertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .opacity(isDimmed ? 0.38 : 1.0)
                        .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.08), value: focusedHour)
                        .contentShape(Rectangle())
                        .onHover { hovering in
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.1)) {
                                if hovering {
                                    focusedHour = bucket.hour
                                } else if focusedHour == bucket.hour {
                                    focusedHour = nil
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Shared Chart Chrome & Helpers

    private var yAxisLabels: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(peakBucket != nil ? AppFormatters.compactCount(maxTokens) : "—")
            Spacer()
            Text(peakBucket != nil ? AppFormatters.compactCount(maxTokens / 2) : "")
            Spacer()
            Text("0")
        }
        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
        .foregroundStyle(.tertiary)
        .frame(width: 36, height: maxBarHeight, alignment: .trailing)
        .padding(.bottom, 18)
    }

    private var horizontalReferenceGuides: some View {
        VStack {
            dashedGuide
            Spacer()
            dashedGuide
            Spacer()
            dashedGuide
        }
        .frame(height: maxBarHeight)
        .padding(.bottom, chartMode == .area ? 0 : 18)
    }

    private var dashedGuide: some View {
        Rectangle()
            .fill(AppleTokens.subtleHairline.opacity(0.55))
            .frame(height: 0.6)
    }

    private var peakBeaconDot: some View {
        ZStack {
            if !reduceMotion {
                Circle()
                    .fill(AppleTokens.geminiTint.opacity(peakPulse ? 0.0 : 0.42))
                    .frame(width: 12, height: 12)
                    .scaleEffect(peakPulse ? 1.55 : 0.72)
            }
            Circle()
                .fill(AppleTokens.geminiTint)
                .frame(width: 5.5, height: 5.5)
        }
    }

    private func floatingValueBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(tint, in: Capsule())
            .shadow(color: tint.opacity(0.32), radius: 5, y: 2)
            .fixedSize()
            .allowsHitTesting(false)
    }

    private func barGradient(for bucket: HourlyTelemetryBucket, isHighlighted: Bool) -> LinearGradient {
        if isHighlighted && bucket.totalTokens > 0 {
            return LinearGradient(
                colors: [AppleTokens.geminiTint, AppleTokens.geminiTint.opacity(0.68)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        if bucket.totalTokens > 0 {
            return LinearGradient(
                colors: [
                    Color.primary.opacity(colorScheme == .dark ? 0.28 : 0.22),
                    Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [Color.primary.opacity(0.06), Color.primary.opacity(0.06)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func curvePoints(for values: [UInt64], width: CGFloat, height: CGFloat) -> [CGPoint] {
        guard values.count >= 2, width > 0, height > 0 else { return [] }
        let padTop: CGFloat = 10
        let padBottom: CGFloat = 4
        let usableH = max(1, height - padTop - padBottom)
        let stepX = width / CGFloat(values.count - 1)
        return values.enumerated().map { idx, val in
            let ratio = Double(val) / Double(maxTokens)
            return CGPoint(
                x: CGFloat(idx) * stepX,
                y: padTop + usableH * (1 - CGFloat(ratio))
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

    private func replayEntranceAnimation() async {
        if reduceMotion {
            barsRevealed = true
            curveProgress = 1
            return
        }
        barsRevealed = false
        curveProgress = 0
        peakPulse = false

        try? await Task.sleep(for: .milliseconds(35))
        guard !Task.isCancelled else { return }

        barsRevealed = true
        withAnimation(.easeOut(duration: 0.72)) {
            curveProgress = 1
        }
        withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
            peakPulse = true
        }
    }

    private var calloutSummary: String {
        if let hour = focusedHour, let b = buckets.first(where: { $0.hour == hour }) {
            let cachePct = b.totalTokens > 0 ? (Double(b.cacheTokens) / Double(b.totalTokens) * 100.0) : 0
            return String(
                format: "%02d:00–%02d:59 · 总消耗 %@ · 缓存 %.0f%% · %llu 轮",
                hour, hour,
                AppFormatters.compactCount(b.totalTokens),
                cachePct,
                b.turns
            )
        }
        if let peak = peakBucket {
            return String(
                format: "峰值时段 %02d:00 (%@) · 悬停或切换视图查看详情",
                peak.hour,
                AppFormatters.compactCount(peak.totalTokens)
            )
        }
        return "24 小时用量分布 · 暂无本地记录"
    }
}

/// Compact 24h sparkbar with staggered entrance animation.
struct Mini24hSparkbarView: View {
    let buckets: [HourlyTelemetryBucket]
    var barHeight: CGFloat = 58

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private var peakHour: Int? {
        guard let peak = buckets.max(by: { $0.totalTokens < $1.totalTokens }), peak.totalTokens > 0 else {
            return nil
        }
        return peak.hour
    }

    private var maxTokens: UInt64 {
        max(1, buckets.map(\.totalTokens).max() ?? 1)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(buckets) { bucket in
                let ratio = Double(bucket.totalTokens) / Double(maxTokens)
                let targetH: CGFloat = bucket.totalTokens > 0 ? max(4, barHeight * ratio) : 2.5
                let h: CGFloat = (appeared || reduceMotion) ? targetH : 2.5
                let isPeak = peakHour == bucket.hour

                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                            .frame(height: barHeight)
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(isPeak ? AppleTokens.geminiTint : Color.primary.opacity(bucket.totalTokens > 0 ? 0.22 : 0.06))
                            .frame(height: h)
                            .animation(
                                reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.16).delay(Double(bucket.hour) * 0.01),
                                value: appeared
                            )
                    }
                    Text(bucket.hour % 6 == 0 ? String(format: "%02d", bucket.hour) : " ")
                        .font(.system(size: 8.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            appeared = true
        }
    }
}
