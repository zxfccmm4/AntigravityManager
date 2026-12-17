import AntigravityCore
import AppKit
import SwiftUI

// MARK: - Pulse Visual Palette & Surface Tokens

enum PulseTheme {
    static func canvasBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.086, green: 0.090, blue: 0.098)   // #161719 deep matte obsidian
            : Color(red: 0.949, green: 0.953, blue: 0.961)   // #F2F3F5 clean porcelain
    }

    static func cardBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.125, green: 0.129, blue: 0.141)   // #202124 Pulse charcoal card
            : Color.white
    }

    static func cardElevatedBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.157, green: 0.161, blue: 0.176)   // #28292D hover / nested tile
            : Color(red: 0.965, green: 0.969, blue: 0.976)
    }

    static func cardBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.065)
            : Color.black.opacity(0.06)
    }

    static func subtleDivider(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.065)
            : Color.black.opacity(0.07)
    }

    static func recessedWell(_ scheme: ColorScheme, tint: Color) -> Color {
        scheme == .dark
            ? tint.opacity(0.085)
            : tint.opacity(0.065)
    }

    static let blue = Color(red: 0.18, green: 0.54, blue: 1.00)
    static let green = Color(red: 0.20, green: 0.84, blue: 0.36)
    static let pink = Color(red: 0.98, green: 0.25, blue: 0.45)
    static let amber = Color(red: 0.98, green: 0.65, blue: 0.08)
    static let cyan = Color(red: 0.24, green: 0.78, blue: 0.98)
    static let yellow = Color(red: 0.99, green: 0.80, blue: 0.18)
    static let purple = Color(red: 0.68, green: 0.42, blue: 0.98)
    static let slate = Color(red: 0.56, green: 0.58, blue: 0.63)
    static let red = Color(red: 1.00, green: 0.29, blue: 0.28)
}

// MARK: - Pulse Card Container

struct PulseCard<Content: View>: View {
    var cornerRadius: CGFloat = 14
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(PulseTheme.cardBackground(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(PulseTheme.cardBorder(scheme), lineWidth: 0.75)
            )
    }
}

// MARK: - Pulse Card Header (Tinted Icon Badge + Colored Title + Optional Trailing)

struct PulseCardHeader<Trailing: View>: View {
    let icon: String
    let title: String
    let tint: Color
    var showChevron: Bool = false
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false
    @State private var bounceTrigger = 0

    init(
        icon: String,
        title: String,
        tint: Color,
        showChevron: Bool = false,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.icon = icon
        self.title = title
        self.tint = tint
        self.showChevron = showChevron
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tint.opacity(scheme == .dark ? 0.18 : 0.13))
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .symbolEffect(.bounce.byLayer, value: bounceTrigger)
            }
            .frame(width: 22, height: 22)
            .scaleEffect(appeared ? 1.0 : 0.72)
            .opacity(appeared ? 1.0 : 0.0)

            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)

            Spacer(minLength: 6)

            trailing()

            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
                appeared = true
            }
            bounceTrigger += 1
        }
        .onDisappear {
            appeared = false
        }
    }
}

extension PulseCardHeader where Trailing == EmptyView {
    init(icon: String, title: String, tint: Color, showChevron: Bool = false) {
        self.init(icon: icon, title: title, tint: tint, showChevron: showChevron) {
            EmptyView()
        }
    }
}

// MARK: - Pulse Status Pill (✓ 正常 / ● macOS / ● 运行中)

struct PulseStatusPill: View {
    let text: String
    let tint: Color
    var symbol: String? = nil
    var showDot: Bool = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
            } else if showDot {
                Circle()
                    .fill(tint)
                    .frame(width: 5.5, height: 5.5)
            }
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(tint.opacity(scheme == .dark ? 0.16 : 0.12))
        )
        .fixedSize()
    }
}

// MARK: - Pulse Page Header (Top Title + Subtitle + Pill Controls)

struct PulsePageHeader<Controls: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var controls: () -> Controls

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            controls()
        }
    }
}

// MARK: - Pulse Pill Segmented Selector (Like "1 分钟 | 5 分钟 | 15 分钟 | 1 小时")

struct PulsePillSegmented<T: Hashable & Identifiable>: View {
    let options: [T]
    @Binding var selection: T
    let label: (T) -> String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { item in
                let active = item == selection
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        selection = item
                    }
                } label: {
                    Text(label(item))
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? .primary : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(active ? (scheme == .dark ? Color.white.opacity(0.14) : Color.white) : Color.clear)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06))
        )
        .overlay(
            Capsule()
                .strokeBorder(PulseTheme.cardBorder(scheme), lineWidth: 0.5)
        )
    }
}

// MARK: - Pulse Circular Action Button

struct PulseCircleButton: View {
    let symbol: String
    var helpText: String = ""
    var isSpinning: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isDisabled ? .tertiary : .primary)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                )
                .overlay(
                    Circle()
                        .strokeBorder(PulseTheme.cardBorder(scheme), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(helpText)
    }
}

// MARK: - Pulse LED Dot-Matrix Chart (Signature Component!)

struct PulseDotMatrixView: View {
    /// Values normalized to 0.0...1.0 for each column (left to right)
    let primaryValues: [Double]
    /// Optional secondary stacked series (bottom accent dots like red system CPU / orange pressure)
    var secondaryValues: [Double] = []
    let primaryColor: Color
    var secondaryColor: Color = PulseTheme.amber
    var rows: Int = 6
    var columns: Int = 36
    var axisLabels: [String] = []
    var showWellBackground: Bool = true
    @Environment(\.colorScheme) private var scheme
    @State private var revealProgress: CGFloat = 0

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                // Layer 1: Always-visible subtle dim dot matrix grid (no blank flash)
                Canvas { context, size in
                    let colCount = max(1, columns)
                    let rowCount = max(1, rows)
                    let cellW = size.width / CGFloat(colCount)
                    let cellH = size.height / CGFloat(rowCount)
                    let dotD = min(cellW, cellH) * 0.56
                    let dimFill = primaryColor.opacity(scheme == .dark ? 0.18 : 0.14)

                    for col in 0..<colCount {
                        for row in 0..<rowCount {
                            let cx = (CGFloat(col) + 0.5) * cellW
                            let cy = (CGFloat(row) + 0.5) * cellH
                            let rect = CGRect(x: cx - dotD / 2, y: cy - dotD / 2, width: dotD, height: dotD)
                            context.fill(Path(ellipseIn: rect), with: .color(dimFill))
                        }
                    }
                }

                // Layer 2: Lit data dots rising smoothly from bottom + sweeping left-to-right
                Canvas { context, size in
                    let colCount = max(1, columns)
                    let rowCount = max(1, rows)
                    let cellW = size.width / CGFloat(colCount)
                    let cellH = size.height / CGFloat(rowCount)
                    let dotD = min(cellW, cellH) * 0.56

                    let pVals = aligned(primaryValues, count: colCount)
                    let sVals = secondaryValues.isEmpty ? Array(repeating: 0.0, count: colCount) : aligned(secondaryValues, count: colCount)

                    for col in 0..<colCount {
                        let pRatio = min(max(pVals[col], 0), 1)
                        let sRatio = min(max(sVals[col], 0), 1)

                        let totalLit = pRatio > 0.01 ? max(1, Int((pRatio * Double(rowCount)).rounded())) : 0
                        let secLit = sRatio > 0.01 ? min(totalLit, max(1, Int((sRatio * Double(rowCount)).rounded()))) : 0

                        for row in 0..<rowCount {
                            let fromBottom = rowCount - 1 - row
                            guard fromBottom < totalLit else { continue }
                            let cx = (CGFloat(col) + 0.5) * cellW
                            let cy = (CGFloat(row) + 0.5) * cellH
                            let rect = CGRect(x: cx - dotD / 2, y: cy - dotD / 2, width: dotD, height: dotD)
                            let fill = fromBottom < secLit ? secondaryColor : primaryColor
                            context.fill(Path(ellipseIn: rect), with: .color(fill))
                        }
                    }
                }
                .mask {
                    GeometryReader { geo in
                        Rectangle()
                            .frame(
                                width: geo.size.width * min(1, revealProgress * 1.15),
                                height: geo.size.height * revealProgress
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !axisLabels.isEmpty {
                HStack {
                    ForEach(Array(axisLabels.enumerated()), id: \.offset) { idx, label in
                        if idx > 0 { Spacer() }
                        Text(label)
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.horizontal, showWellBackground ? 10 : 0)
        .padding(.vertical, showWellBackground ? 8 : 0)
        .background {
            if showWellBackground {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(PulseTheme.recessedWell(scheme, tint: primaryColor))
            }
        }
        .onAppear {
            revealProgress = 0
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.75).delay(0.06)) {
                revealProgress = 1.0
            }
        }
        .onDisappear {
            revealProgress = 0
        }
    }

    private func aligned(_ values: [Double], count: Int) -> [Double] {
        guard !values.isEmpty else { return Array(repeating: 0, count: count) }
        if values.count == count { return values }
        if values.count < count {
            return Array(repeating: 0, count: count - values.count) + values
        }
        var out = Array(repeating: 0.0, count: count)
        let step = Double(values.count) / Double(count)
        for i in 0..<count {
            let start = Int(Double(i) * step)
            let end = max(start + 1, min(values.count, Int(Double(i + 1) * step)))
            let slice = values[start..<end]
            out[i] = slice.reduce(0, +) / Double(slice.count)
        }
        return out
    }
}

// MARK: - Pulse Multi-Segment Donut Chart (Like "内存构成")

struct PulseDonutSegment: Identifiable {
    let id = UUID()
    let label: String
    let value: Double
    let valueText: String
    let color: Color
}

struct PulseDonutChart: View {
    let segments: [PulseDonutSegment]
    let centerValue: String
    let centerSubtitle: String
    var size: CGFloat = 104
    var lineWidth: CGFloat = 12
    @Environment(\.colorScheme) private var scheme
    @State private var sweepProgress: Double = 0

    private var total: Double {
        max(0.001, segments.map { max(0, $0.value) }.reduce(0, +))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07),
                    lineWidth: lineWidth
                )

            let ranges = segmentRanges()
            ForEach(Array(ranges.enumerated()), id: \.offset) { _, item in
                let scaledStart = item.start * sweepProgress
                let scaledEnd = max(scaledStart, (item.end - 0.012) * sweepProgress)
                if scaledEnd - scaledStart > 0.004 {
                    Circle()
                        .trim(from: scaledStart, to: scaledEnd)
                        .stroke(item.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            }

            VStack(spacing: 1) {
                Text(centerValue)
                    .font(.system(size: 19, weight: .bold))
                    .monospacedDigit()
                Text(centerSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .scaleEffect(sweepProgress > 0.1 ? 1.0 : 0.85)
            .opacity(sweepProgress > 0.1 ? 1.0 : 0.0)
        }
        .frame(width: size, height: size)
        .onAppear {
            sweepProgress = 0
            withAnimation(.spring(response: 0.85, dampingFraction: 0.78).delay(0.08)) {
                sweepProgress = 1.0
            }
        }
        .onDisappear {
            sweepProgress = 0
        }
    }

    private func segmentRanges() -> [(start: Double, end: Double, color: Color)] {
        var cursor: Double = 0
        var out: [(Double, Double, Color)] = []
        for seg in segments {
            let frac = max(0, seg.value) / total
            let next = min(1.0, cursor + frac)
            out.append((cursor, next, seg.color))
            cursor = next
        }
        return out
    }
}

// MARK: - Pulse Key-Value Row (Clean Label + Right-Aligned Bold Value)

struct PulseKeyValueRow: View {
    let label: String
    let value: String
    var valueColor: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
        }
    }
}

// MARK: - Pulse Thin Progress Bar (For Core Grids & Ranked Lists)

struct PulseThinBar: View {
    let fraction: Double
    let tint: Color
    var height: CGFloat = 4
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false

    private var clamped: Double { min(max(fraction.isFinite ? fraction : 0, 0), 1) }

    var body: some View {
        GeometryReader { geo in
            let activeFraction = appeared ? clamped : 0
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07))
                if activeFraction > 0.005 {
                    Capsule()
                        .fill(tint)
                        .frame(width: max(height, geo.size.width * activeFraction))
                }
            }
        }
        .frame(height: height)
        .onAppear {
            appeared = false
            withAnimation(.spring(response: 0.72, dampingFraction: 0.80).delay(0.08)) {
                appeared = true
            }
        }
        .onDisappear {
            appeared = false
        }
    }
}

// MARK: - Pulse Mini Stat Column (Used inside Metric Cards)

struct PulseMiniStat: View {
    let label: String
    let value: String
    var valueColor: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 12.5, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
