import AntigravityCore
import SwiftUI

// MARK: - 1. Animated Token Composition Donut Chart

struct TokenCompositionDonutView: View {
    private struct Slice: Identifiable {
        let id: String
        let label: String
        let count: UInt64
        let color: Color
        let startFraction: Double
        let endFraction: Double
        let sharePercent: Double
    }

    let snapshot: TelemetrySnapshot

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredSliceId: String?
    @State private var revealProgress: Double = 0

    private var totalIncluded: UInt64 {
        snapshot.totalInputTokens + snapshot.totalOutputTokens + snapshot.totalCacheTokens + snapshot.totalThinkingTokens
    }

    private var slices: [Slice] {
        let raw: [(id: String, label: String, count: UInt64, color: Color)] = [
            ("cache", "缓存复用", snapshot.totalCacheTokens, AppleTokens.healthy),
            ("input", "新增输入", snapshot.totalInputTokens, AppleTokens.geminiTint),
            ("output", "模型输出", snapshot.totalOutputTokens, AppleTokens.claudeTint),
            ("thinking", "思考推理", snapshot.totalThinkingTokens, .purple)
        ]

        let total = max(1, totalIncluded)
        var cursor: Double = 0
        var result: [Slice] = []
        for item in raw where item.count > 0 {
            let fraction = Double(item.count) / Double(total)
            let start = cursor
            let end = min(1.0, cursor + fraction)
            cursor = end
            result.append(
                Slice(
                    id: item.id,
                    label: item.label,
                    count: item.count,
                    color: item.color,
                    startFraction: start,
                    endFraction: end,
                    sharePercent: fraction * 100.0
                )
            )
        }
        return result
    }

    private var activeSlice: Slice? {
        guard let hoveredSliceId else { return nil }
        return slices.first(where: { $0.id == hoveredSliceId })
    }

    private var dataSignature: String {
        "\(snapshot.range.rawValue)-\(snapshot.totalInputTokens)-\(snapshot.totalOutputTokens)-\(snapshot.totalCacheTokens)-\(snapshot.totalThinkingTokens)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Token 结构构成")
                        .font(.subheadline.weight(.semibold))
                    Text("悬停图例查看各类 Token 占比")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if totalIncluded > 0 {
                    SemanticMicroPill(
                        text: String(format: "缓存 %.0f%%", snapshot.cacheHitRate),
                        color: AppleTokens.healthy
                    )
                }
            }

            if slices.isEmpty {
                VStack(spacing: 8) {
                    Circle()
                        .stroke(AppleTokens.elevatedSurface, lineWidth: 12)
                        .frame(width: 108, height: 108)
                    Text("暂无 Token 构成数据")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, minHeight: 150)
            } else {
                HStack(spacing: 18) {
                    donutRing
                        .frame(width: 132, height: 132)

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(slices) { slice in
                            let isHovered = hoveredSliceId == slice.id
                            let isDimmed = hoveredSliceId != nil && !isHovered

                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(slice.color)
                                    .frame(width: 9, height: 9)
                                    .scaleEffect(isHovered ? 1.25 : 1.0)

                                Text(slice.label)
                                    .font(.caption.weight(isHovered ? .semibold : .medium))
                                    .foregroundStyle(.primary)

                                Spacer(minLength: 4)

                                Text(AppFormatters.compactCount(slice.count))
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)

                                Text(String(format: "%.0f%%", slice.sharePercent))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 34, alignment: .trailing)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isHovered ? slice.color.opacity(0.11) : Color.clear)
                            )
                            .opacity(isDimmed ? 0.45 : 1.0)
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.14)) {
                                    if hovering {
                                        hoveredSliceId = slice.id
                                    } else if hoveredSliceId == slice.id {
                                        hoveredSliceId = nil
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(minHeight: 150)
            }
        }
        .task(id: dataSignature) {
            if reduceMotion {
                revealProgress = 1
                return
            }
            revealProgress = 0
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.82, bounce: 0.12)) {
                revealProgress = 1
            }
        }
    }

    private var donutRing: some View {
        let gap: Double = slices.count > 1 ? 0.012 : 0
        let progress = reduceMotion ? 1.0 : revealProgress

        return ZStack {
            Circle()
                .stroke(
                    Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.065),
                    lineWidth: 14
                )

            ForEach(slices) { slice in
                let isHovered = hoveredSliceId == slice.id
                let isDimmed = hoveredSliceId != nil && !isHovered
                let segStart = slice.startFraction * progress
                let rawEnd = slice.endFraction * progress
                let segEnd = max(segStart, rawEnd - (slice.endFraction - slice.startFraction > gap * 2 ? gap : 0))

                if segEnd > segStart + 0.002 {
                    Circle()
                        .trim(from: segStart, to: segEnd)
                        .stroke(
                            slice.color,
                            style: StrokeStyle(
                                lineWidth: isHovered ? 18 : 14,
                                lineCap: .round
                            )
                        )
                        .rotationEffect(.degrees(-90))
                        .opacity(isDimmed ? 0.35 : 1.0)
                        .shadow(
                            color: isHovered ? slice.color.opacity(0.45) : .clear,
                            radius: isHovered ? 8 : 0
                        )
                        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.16), value: hoveredSliceId)
                }
            }

            VStack(spacing: 2) {
                if let active = activeSlice {
                    Text(String(format: "%.1f%%", active.sharePercent))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(active.color)
                    Text(active.label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                } else {
                    Text(AppFormatters.compactCount(totalIncluded))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("含思考总计")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 18)
        }
    }
}

// MARK: - 2. Animated Recent Turns Throughput / Cache Trend Chart

struct ThroughputTrendChartView: View {
    private enum Metric: String, CaseIterable, Identifiable {
        case tps = "速率"
        case cache = "缓存"

        var id: String { rawValue }
    }

    let turns: [TelemetryTurn]
    let avgTps: Double
    let avgCacheHit: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var metric: Metric = .tps
    @State private var hoveredIndex: Int?
    @State private var drawProgress: CGFloat = 0

    private var chronologicalTurns: [TelemetryTurn] {
        // `recentTurns` is newest-first; plot oldest -> newest left-to-right (up to 36 turns)
        Array(turns.prefix(36).reversed())
    }

    private var values: [Double] {
        chronologicalTurns.map { metric == .tps ? $0.tps : $0.cacheHitRate }
    }

    private var maxValue: Double {
        if metric == .cache { return 100.0 }
        return max(10.0, (values.max() ?? 10.0) * 1.12)
    }

    private var benchmarkValue: Double {
        metric == .tps ? avgTps : avgCacheHit
    }

    private var accentTint: Color {
        metric == .tps ? AppleTokens.claudeTint : AppleTokens.healthy
    }

    private var dataSignature: String {
        let firstId = chronologicalTurns.first?.id ?? ""
        let lastId = chronologicalTurns.last?.id ?? ""
        return "\(metric.rawValue)-\(chronologicalTurns.count)-\(firstId)-\(lastId)"
    }

    var body: some View {
        let items = chronologicalTurns
        let hoveredTurn = hoveredIndex.flatMap { idx in (idx >= 0 && idx < items.count) ? items[idx] : nil }

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(metric == .tps ? "近期生成速率曲线" : "近期缓存命中波动")
                        .font(.subheadline.weight(.semibold))
                    Text(subtitleText(hoveredTurn: hoveredTurn))
                        .font(.caption2)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Picker("", selection: $metric) {
                    ForEach(Metric.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 104)
            }

            if items.count < 2 {
                VStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text("至少需要 2 轮会话记录以绘制趋势曲线")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, minHeight: 150)
            } else {
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let pts = computePoints(values: values, width: w, height: h)
                    let avgY = yPosition(for: benchmarkValue, height: h)
                    let peakIdx = values.enumerated().max(by: { $0.element < $1.element })?.offset

                    ZStack(alignment: .topLeading) {
                        // Subtle top/mid/bottom guides
                        VStack {
                            Rectangle().fill(AppleTokens.subtleHairline.opacity(0.45)).frame(height: 0.6)
                            Spacer()
                            Rectangle().fill(AppleTokens.subtleHairline.opacity(0.45)).frame(height: 0.6)
                            Spacer()
                            Rectangle().fill(AppleTokens.subtleHairline.opacity(0.45)).frame(height: 0.6)
                        }

                        // Dashed average benchmark line
                        if benchmarkValue > 0 {
                            Path { p in
                                p.move(to: CGPoint(x: 0, y: avgY))
                                p.addLine(to: CGPoint(x: w, y: avgY))
                            }
                            .stroke(
                                accentTint.opacity(0.42),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                            )

                            Text(metric == .tps ? String(format: "均值 %.0f", benchmarkValue) : String(format: "均值 %.0f%%", benchmarkValue))
                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(accentTint)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(AppleTokens.surfaceBackground.opacity(0.92), in: Capsule())
                                .position(x: max(30, w - 34), y: max(10, avgY - 10))
                        }

                        // Smooth Area Fill
                        smoothAreaPath(points: pts, baselineY: h)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        accentTint.opacity(colorScheme == .dark ? 0.30 : 0.22),
                                        accentTint.opacity(0.01)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .mask(
                                Rectangle()
                                    .scaleEffect(x: reduceMotion ? 1 : drawProgress, y: 1, anchor: .leading)
                            )

                        // Smooth Luminous Line
                        smoothLinePath(points: pts)
                            .trim(from: 0, to: reduceMotion ? 1 : drawProgress)
                            .stroke(
                                accentTint,
                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                            )
                            .shadow(color: accentTint.opacity(0.32), radius: 5, y: 2)

                        // Focus / Peak Point
                        if let activeIdx = hoveredIndex ?? peakIdx, activeIdx < pts.count {
                            let pt = pts[activeIdx]
                            let val = values[activeIdx]

                            if hoveredIndex != nil {
                                Path { p in
                                    p.move(to: CGPoint(x: pt.x, y: 4))
                                    p.addLine(to: CGPoint(x: pt.x, y: h))
                                }
                                .stroke(accentTint.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            }

                            ZStack {
                                Circle()
                                    .fill(accentTint.opacity(0.24))
                                    .frame(width: hoveredIndex != nil ? 16 : 12, height: hoveredIndex != nil ? 16 : 12)
                                Circle()
                                    .fill(AppleTokens.surfaceBackground)
                                    .frame(width: 8, height: 8)
                                Circle()
                                    .fill(accentTint)
                                    .frame(width: 5.5, height: 5.5)
                            }
                            .position(pt)
                            .opacity(reduceMotion ? 1 : (drawProgress > 0.72 ? 1 : 0))

                            if hoveredIndex != nil {
                                let label = metric == .tps
                                    ? String(format: "%.1f tok/s", val)
                                    : String(format: "%.0f%%", val)
                                Text(label)
                                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2.5)
                                    .background(accentTint, in: Capsule())
                                    .shadow(color: accentTint.opacity(0.32), radius: 5, y: 2)
                                    .position(x: min(max(pt.x, 38), max(38, w - 38)), y: max(14, pt.y - 20))
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            guard items.count >= 2, w > 0 else { return }
                            let idx = Int(round((location.x / w) * CGFloat(items.count - 1)))
                            let clamped = min(max(idx, 0), items.count - 1)
                            if hoveredIndex != clamped {
                                withAnimation(reduceMotion ? nil : .spring(duration: 0.16, bounce: 0.08)) {
                                    hoveredIndex = clamped
                                }
                            }
                        case .ended:
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                                hoveredIndex = nil
                            }
                        }
                    }
                }
                .frame(height: 150)
            }
        }
        .task(id: dataSignature) {
            if reduceMotion {
                drawProgress = 1
                return
            }
            drawProgress = 0
            try? await Task.sleep(for: .milliseconds(45))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.78)) {
                drawProgress = 1
            }
        }
    }

    private func subtitleText(hoveredTurn: TelemetryTurn?) -> String {
        if let turn = hoveredTurn {
            return String(format: "%@ · %@ · %.1f tok/s · 缓存 %.0f%%", turn.timeLabel, turn.model, turn.tps, turn.cacheHitRate)
        }
        if metric == .tps {
            let peak = values.max() ?? 0
            return String(format: "最近 %d 轮 · 峰值 %.1f tok/s · 均值 %.1f tok/s", chronologicalTurns.count, peak, avgTps)
        }
        return String(format: "最近 %d 轮 · 平均缓存命中 %.1f%%", chronologicalTurns.count, avgCacheHit)
    }

    private func yPosition(for value: Double, height: CGFloat) -> CGFloat {
        let padTop: CGFloat = 12
        let padBottom: CGFloat = 8
        let usableH = max(1, height - padTop - padBottom)
        let ratio = min(max(value / maxValue, 0), 1)
        return padTop + usableH * (1 - CGFloat(ratio))
    }

    private func computePoints(values: [Double], width: CGFloat, height: CGFloat) -> [CGPoint] {
        guard values.count >= 2, width > 0, height > 0 else { return [] }
        let stepX = width / CGFloat(values.count - 1)
        return values.enumerated().map { idx, v in
            CGPoint(x: CGFloat(idx) * stepX, y: yPosition(for: v, height: height))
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
