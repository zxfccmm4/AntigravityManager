import AntigravityCore
import AppKit
import SwiftUI

// MARK: - ClaudeBar-Inspired Atmospheric Palette (Adaptive Light & Dark)

struct MenuBarPalette {
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    // MARK: Backdrop & Ambient Glows

    var backgroundGradient: LinearGradient {
        if isDark {
            return LinearGradient(
                colors: [
                    Color(red: 0.115, green: 0.078, blue: 0.215),
                    Color(red: 0.165, green: 0.098, blue: 0.275),
                    Color(red: 0.205, green: 0.118, blue: 0.315)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [
                Color(red: 0.984, green: 0.968, blue: 1.000),
                Color(red: 0.960, green: 0.938, blue: 0.990),
                Color(red: 0.976, green: 0.944, blue: 0.978)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var orbPurple: Color {
        Color(red: 0.55, green: 0.32, blue: 0.88).opacity(isDark ? 0.36 : 0.13)
    }

    var orbPink: Color {
        Color(red: 0.88, green: 0.36, blue: 0.66).opacity(isDark ? 0.28 : 0.10)
    }

    // MARK: Card & Control Surfaces

    var cardGradient: LinearGradient {
        if isDark {
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.145),
                    Color.white.opacity(0.075)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [
                Color.white.opacity(0.96),
                Color.white.opacity(0.86)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var cardBorder: Color {
        isDark
            ? Color.white.opacity(0.19)
            : Color(red: 0.50, green: 0.30, blue: 0.82).opacity(0.14)
    }

    var cardHoverBorder: Color {
        isDark
            ? Color.white.opacity(0.30)
            : Color(red: 0.50, green: 0.30, blue: 0.82).opacity(0.24)
    }

    var cardShadow: Color {
        isDark
            ? Color.black.opacity(0.24)
            : Color(red: 0.36, green: 0.20, blue: 0.65).opacity(0.09)
    }

    var controlFill: Color {
        isDark
            ? Color.white.opacity(0.115)
            : Color.white.opacity(0.88)
    }

    var controlHoverFill: Color {
        isDark
            ? Color.white.opacity(0.18)
            : Color.white.opacity(0.98)
    }

    var controlBorder: Color {
        isDark
            ? Color.white.opacity(0.20)
            : Color(red: 0.48, green: 0.28, blue: 0.80).opacity(0.14)
    }

    var rowHoverFill: Color {
        isDark
            ? Color.white.opacity(0.09)
            : Color(red: 0.48, green: 0.28, blue: 0.80).opacity(0.065)
    }

    var rowSelectedFill: Color {
        isDark
            ? Color(red: 0.85, green: 0.35, blue: 0.65).opacity(0.16)
            : Color(red: 0.78, green: 0.28, blue: 0.58).opacity(0.09)
    }

    var dividerColor: Color {
        isDark
            ? Color.white.opacity(0.11)
            : Color(red: 0.40, green: 0.24, blue: 0.68).opacity(0.10)
    }

    var panelBorder: Color {
        isDark
            ? Color.white.opacity(0.22)
            : Color(red: 0.48, green: 0.28, blue: 0.80).opacity(0.16)
    }

    // MARK: Typography

    var textPrimary: Color {
        isDark
            ? Color.white.opacity(0.95)
            : Color(red: 0.14, green: 0.10, blue: 0.24)
    }

    var textSecondary: Color {
        isDark
            ? Color.white.opacity(0.68)
            : Color(red: 0.36, green: 0.30, blue: 0.48)
    }

    var textTertiary: Color {
        isDark
            ? Color.white.opacity(0.48)
            : Color(red: 0.52, green: 0.46, blue: 0.64)
    }

    // MARK: Accents & Semantic Status

    var coralAccent: Color {
        isDark
            ? Color(red: 0.98, green: 0.54, blue: 0.44)
            : Color(red: 0.93, green: 0.45, blue: 0.38)
    }

    var pinkHot: Color {
        isDark
            ? Color(red: 0.86, green: 0.34, blue: 0.64)
            : Color(red: 0.78, green: 0.27, blue: 0.57)
    }

    var purpleVibrant: Color {
        isDark
            ? Color(red: 0.56, green: 0.34, blue: 0.90)
            : Color(red: 0.48, green: 0.26, blue: 0.82)
    }

    var goldenChart: Color {
        isDark
            ? Color(red: 1.00, green: 0.82, blue: 0.12)
            : Color(red: 0.96, green: 0.74, blue: 0.04)
    }

    var accentGradient: LinearGradient {
        LinearGradient(
            colors: [coralAccent, pinkHot],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var avatarGradient: LinearGradient {
        LinearGradient(
            colors: [purpleVibrant, pinkHot],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var statusHealthy: Color {
        isDark
            ? Color(red: 0.33, green: 0.90, blue: 0.66)
            : Color(red: 0.16, green: 0.74, blue: 0.52)
    }

    var statusWarning: Color {
        isDark
            ? Color(red: 0.98, green: 0.72, blue: 0.32)
            : Color(red: 0.90, green: 0.58, blue: 0.16)
    }

    var statusCritical: Color {
        isDark
            ? Color(red: 0.98, green: 0.42, blue: 0.52)
            : Color(red: 0.89, green: 0.28, blue: 0.38)
    }

    var statusDepleted: Color {
        isDark
            ? Color(red: 0.84, green: 0.24, blue: 0.34)
            : Color(red: 0.74, green: 0.18, blue: 0.28)
    }

    var progressTrack: Color {
        isDark
            ? Color.white.opacity(0.14)
            : Color(red: 0.42, green: 0.26, blue: 0.70).opacity(0.10)
    }

    func statusColor(for level: QuotaHealthLevel) -> Color {
        switch level {
        case .healthy: statusHealthy
        case .warning: statusWarning
        case .critical: statusCritical
        case .depleted: statusDepleted
        case .unknown: textTertiary
        }
    }

    /// ClaudeBar signature progress gradients:
    /// healthy blends vibrant purple into bright mint-emerald; warning amber into coral; low coral into crimson.
    func progressGradient(for level: QuotaHealthLevel) -> LinearGradient {
        let colors: [Color] = switch level {
        case .healthy:
            [purpleVibrant, statusHealthy]
        case .warning:
            [statusWarning, coralAccent]
        case .critical, .depleted:
            [statusCritical, statusDepleted]
        case .unknown:
            [textTertiary.opacity(0.5), textTertiary.opacity(0.35)]
        }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }
}

// MARK: - Quota Health Level

enum QuotaHealthLevel: Equatable {
    case healthy
    case warning
    case critical
    case depleted
    case unknown

    init(percent: Double?) {
        guard let percent else {
            self = .unknown
            return
        }
        if percent <= 0.5 {
            self = .depleted
        } else if percent < 15 {
            self = .critical
        } else if percent < 35 {
            self = .warning
        } else {
            self = .healthy
        }
    }

    var badgeText: String {
        switch self {
        case .healthy: "健康"
        case .warning: "偏低"
        case .critical: "紧张"
        case .depleted: "耗尽"
        case .unknown: "未知"
        }
    }

    var severityRank: Int {
        switch self {
        case .depleted: 4
        case .critical: 3
        case .warning: 2
        case .healthy: 1
        case .unknown: 0
        }
    }

    static func worst(_ levels: [QuotaHealthLevel]) -> QuotaHealthLevel {
        levels.max(by: { $0.severityRank < $1.severityRank }) ?? .unknown
    }
}

// MARK: - Email Privacy Masking (Delegates to Unified AccountPrivacyMask)

enum MenuBarEmailMask {
    static func format(_ email: String, masked: Bool) -> String {
        AccountPrivacyMask.compactMenuBarEmail(email, masked: masked)
    }
}

// MARK: - Atmospheric Backdrop with Soft Radial Glow Orbs

struct ClaudeBarBackdrop: View {
    let palette: MenuBarPalette

    var body: some View {
        ZStack {
            palette.backgroundGradient

            GeometryReader { geo in
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [palette.orbPurple, .clear],
                                center: .center,
                                startRadius: 0,
                                endRadius: 130
                            )
                        )
                        .frame(width: 260, height: 260)
                        .offset(x: -70, y: -90)
                        .blur(radius: 36)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [palette.orbPink, .clear],
                                center: .center,
                                startRadius: 0,
                                endRadius: 115
                            )
                        )
                        .frame(width: 230, height: 230)
                        .offset(x: geo.size.width - 110, y: geo.size.height - 140)
                        .blur(radius: 32)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Frosted Bento Card Modifier

private struct ClaudeBarCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let padding: EdgeInsets
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .padding(padding)
            .background(shape.fill(palette.cardGradient))
            .overlay(
                shape.stroke(
                    isHovered && interactive ? palette.cardHoverBorder : palette.cardBorder,
                    lineWidth: 1
                )
            )
            .shadow(
                color: palette.cardShadow,
                radius: palette.isDark ? 6 : (isHovered && interactive ? 10 : 6),
                y: palette.isDark ? 2 : 3
            )
            .scaleEffect(interactive && isHovered ? 1.012 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .onHover { hovering in
                if interactive { isHovered = hovering }
            }
    }
}

extension View {
    func claudeBarCard(
        cornerRadius: CGFloat = 14,
        padding: EdgeInsets = EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12),
        interactive: Bool = false
    ) -> some View {
        modifier(ClaudeBarCardModifier(cornerRadius: cornerRadius, padding: padding, interactive: interactive))
    }
}

// MARK: - Concentric Pulsing Status Dot

struct ClaudeBarPulsingDot: View {
    let color: Color
    let isPulsing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseScale: CGFloat = 1.0
    @State private var pulseOpacity: Double = 0.55

    var body: some View {
        ZStack {
            Circle()
                .stroke(color, lineWidth: 1.75)
                .frame(width: 15, height: 15)
                .scaleEffect(isPulsing && !reduceMotion ? pulseScale : 1.0)
                .opacity(isPulsing && !reduceMotion ? pulseOpacity : 0.48)

            Circle()
                .fill(color)
                .frame(width: 7.5, height: 7.5)
        }
        .frame(width: 16, height: 16)
        .onAppear { updatePulse() }
        .onChange(of: isPulsing) { updatePulse() }
    }

    private func updatePulse() {
        if isPulsing && !reduceMotion {
            pulseScale = 0.92
            pulseOpacity = 0.72
            withAnimation(.easeOut(duration: 1.05).repeatForever(autoreverses: false)) {
                pulseScale = 1.45
                pulseOpacity = 0.0
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                pulseScale = 1.0
                pulseOpacity = 0.48
            }
        }
    }
}

// MARK: - Compact Status Badge

struct ClaudeBarStatusBadge: View {
    let text: String
    let color: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(color.opacity(colorScheme == .dark ? 0.88 : 0.90))
                    .shadow(color: colorScheme == .light ? color.opacity(0.28) : .clear, radius: 2, y: 1)
            )
            .fixedSize()
    }
}

// MARK: - Animated Gradient Progress Bar with Shimmer & Glow (ClaudeBar Style)

private struct ClaudeBarFillPillShape: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(progress, 0), 1)
        guard clamped > 0.002, rect.width > 0, rect.height > 0 else {
            return Path()
        }
        let fillW = min(rect.width, max(rect.height, rect.width * clamped))
        let fillRect = CGRect(x: rect.minX, y: rect.minY, width: fillW, height: rect.height)
        return Path(roundedRect: fillRect, cornerRadius: rect.height / 2)
    }
}

struct ClaudeBarGradientBar: View {
    let fraction: Double
    let gradient: LinearGradient
    var glowColor: Color? = nil
    var height: CGFloat = 5.5
    var entranceDelay: Double = 0
    var shimmerEnabled: Bool = true
    var isBoosted: Bool = false
    var isPulsingLow: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var revealed = false
    @State private var shimmerPhase: CGFloat = -0.6
    @State private var lowPulse = false

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)
        let clamped = min(max(fraction.isFinite ? fraction : 0, 0), 1)
        let displayed = (revealed || reduceMotion) ? clamped : 0
        let resolvedGlow = glowColor ?? palette.purpleVibrant

        GeometryReader { geo in
            let w = geo.size.width
            let fillW = displayed > 0.002 ? min(w, max(height, w * displayed)) : 0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.progressTrack)

                if displayed > 0.002, w > 0 {
                    ClaudeBarFillPillShape(progress: displayed)
                        .fill(gradient)
                        .overlay {
                            if shimmerEnabled && !reduceMotion && displayed > 0.05 {
                                LinearGradient(
                                    colors: [
                                        .clear,
                                        Color.white.opacity(palette.isDark ? 0.42 : 0.55),
                                        .clear
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: max(22, w * 0.34))
                                .rotationEffect(.degrees(16))
                                .offset(x: shimmerPhase * (w + 48))
                                .mask(ClaudeBarFillPillShape(progress: displayed))
                            }
                        }
                        .shadow(
                            color: resolvedGlow.opacity(
                                isBoosted
                                    ? (palette.isDark ? 0.58 : 0.36)
                                    : (isPulsingLow && lowPulse
                                        ? (palette.isDark ? 0.62 : 0.38)
                                        : (palette.isDark ? 0.30 : 0.16))
                            ),
                            radius: isBoosted ? 6.5 : (isPulsingLow && lowPulse ? 6 : 3.5),
                            y: 1
                        )

                    if displayed > 0.04 && displayed < 0.992 && !reduceMotion {
                        Circle()
                            .fill(Color.white.opacity(isBoosted ? 0.96 : 0.80))
                            .frame(width: max(2.4, height * 0.56), height: max(2.4, height * 0.56))
                            .shadow(color: resolvedGlow.opacity(0.85), radius: isBoosted ? 4 : 2.5)
                            .offset(x: max(0, fillW - height * 0.78))
                    }
                }
            }
        }
        .frame(height: height)
        .animation(
            reduceMotion ? nil : .spring(duration: 0.68, bounce: 0.15),
            value: displayed
        )
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.18),
            value: isBoosted
        )
        .task {
            if reduceMotion {
                revealed = true
                return
            }
            if entranceDelay > 0 {
                try? await Task.sleep(for: .milliseconds(Int(entranceDelay * 1000)))
            }
            guard !Task.isCancelled else { return }
            revealed = true

            if isPulsingLow {
                withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                    lowPulse = true
                }
            }

            guard shimmerEnabled else { return }
            try? await Task.sleep(for: .milliseconds(260))
            while !Task.isCancelled {
                triggerShimmerSweep()
                try? await Task.sleep(for: .milliseconds(3600))
            }
        }
        .onChange(of: clamped) { _, _ in
            guard !reduceMotion, shimmerEnabled, revealed else { return }
            triggerShimmerSweep()
        }
        .onChange(of: isBoosted) { _, boosted in
            guard boosted, !reduceMotion, shimmerEnabled, revealed else { return }
            triggerShimmerSweep()
        }
    }

    private func triggerShimmerSweep() {
        shimmerPhase = -0.75
        withAnimation(.easeInOut(duration: 0.92)) {
            shimmerPhase = 1.25
        }
    }
}

// MARK: - Rolling Animated Numerals for Menu Bar Hero Stats

private struct RollingPercentDisplay: View, Animatable {
    nonisolated var value: Double
    let showOneDecimal: Bool

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let clamped = min(max(value.isFinite ? value : 0, 0), 100)
        let text: String = {
            if clamped <= 0.001 { return "0" }
            if showOneDecimal && clamped < 10.0 {
                return String(format: "%.1f", clamped)
            }
            return "\(Int(clamped.rounded()))"
        }()

        Text(text)
            .monospacedDigit()
    }
}

struct ClaudeBarAnimatedPercentText: View {
    let target: Double
    var delay: Double = 0
    var font: Font = .system(size: 26, weight: .heavy, design: .rounded)
    var color: Color = .primary
    var glowColor: Color = .clear
    var glowRadius: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: Double = 0
    @State private var hasAppeared = false

    private var prefersDecimal: Bool {
        let clamped = min(max(target, 0), 100)
        return clamped > 0.001 && clamped < 10.0 && abs(clamped - clamped.rounded()) >= 0.05
    }

    var body: some View {
        RollingPercentDisplay(value: reduceMotion ? target : displayed, showOneDecimal: prefersDecimal)
            .font(font)
            .foregroundStyle(color)
            .shadow(color: glowColor, radius: glowRadius, y: 1)
            .task {
                guard !hasAppeared else { return }
                hasAppeared = true
                if reduceMotion {
                    displayed = target
                    return
                }
                if delay > 0 {
                    try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
                }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.62)) {
                    displayed = target
                }
            }
            .onChange(of: target) { _, newValue in
                guard hasAppeared else { return }
                if reduceMotion {
                    displayed = newValue
                } else {
                    withAnimation(.spring(duration: 0.56, bounce: 0.08)) {
                        displayed = newValue
                    }
                }
            }
    }
}

private struct RollingIntegerDisplay: View, Animatable {
    nonisolated var value: Double

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text("\(Int(max(0, value).rounded()))")
            .monospacedDigit()
    }
}

struct ClaudeBarAnimatedIntegerText: View {
    let target: Double
    var delay: Double = 0
    var font: Font = .system(size: 24, weight: .heavy, design: .rounded)
    var color: Color = .primary
    var glowColor: Color = .clear
    var glowRadius: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: Double = 0
    @State private var hasAppeared = false

    var body: some View {
        RollingIntegerDisplay(value: reduceMotion ? target : displayed)
            .font(font)
            .foregroundStyle(color)
            .shadow(color: glowColor, radius: glowRadius, y: 1)
            .task {
                guard !hasAppeared else { return }
                hasAppeared = true
                if reduceMotion {
                    displayed = target
                    return
                }
                if delay > 0 {
                    try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
                }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.62)) {
                    displayed = target
                }
            }
            .onChange(of: target) { _, newValue in
                guard hasAppeared else { return }
                if reduceMotion {
                    displayed = newValue
                } else {
                    withAnimation(.spring(duration: 0.56, bounce: 0.08)) {
                        displayed = newValue
                    }
                }
            }
    }
}

private struct RollingCompactCountDisplay: View, Animatable {
    nonisolated var scaledValue: Double
    let suffix: String
    let decimals: Int

    nonisolated var animatableData: Double {
        get { scaledValue }
        set { scaledValue = newValue }
    }

    var body: some View {
        let clamped = max(0, scaledValue)
        let text: String = {
            if decimals == 2 { return String(format: "%.2f%@", clamped, suffix) }
            if decimals == 1 { return String(format: "%.1f%@", clamped, suffix) }
            return "\(Int(clamped.rounded()))\(suffix)"
        }()
        Text(text)
            .monospacedDigit()
    }
}

struct ClaudeBarAnimatedCompactCountText: View {
    let targetCount: UInt64
    var delay: Double = 0
    var font: Font = .system(size: 24, weight: .heavy, design: .rounded)
    var color: Color = .primary
    var glowColor: Color = .clear
    var glowRadius: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayedScaled: Double = 0
    @State private var hasAppeared = false

    private var decomposed: (scaled: Double, suffix: String, decimals: Int) {
        let d = Double(targetCount)
        if d >= 1_000_000_000 { return (d / 1_000_000_000, "B", 2) }
        if d >= 1_000_000 { return (d / 1_000_000, "M", 2) }
        if d >= 1_000 { return (d / 1_000, "K", 1) }
        return (d, "", 0)
    }

    var body: some View {
        let target = decomposed
        RollingCompactCountDisplay(
            scaledValue: reduceMotion ? target.scaled : displayedScaled,
            suffix: target.suffix,
            decimals: target.decimals
        )
        .font(font)
        .foregroundStyle(color)
        .shadow(color: glowColor, radius: glowRadius, y: 1)
        .task {
            guard !hasAppeared else { return }
            hasAppeared = true
            if reduceMotion {
                displayedScaled = target.scaled
                return
            }
            if delay > 0 {
                try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.68)) {
                displayedScaled = target.scaled
            }
        }
        .onChange(of: targetCount) { _, _ in
            guard hasAppeared else { return }
            let next = decomposed.scaled
            if reduceMotion {
                displayedScaled = next
            } else {
                withAnimation(.spring(duration: 0.56, bounce: 0.08)) {
                    displayedScaled = next
                }
            }
        }
    }
}

// MARK: - Multi-Style macOS Status Bar Icon Renderer (Shared by NSStatusItem & Settings Preview)

@MainActor
enum MenuBarStatusIconRenderer {
    struct Presentation {
        let image: NSImage?
        let title: String
    }

    static func render(
        style: MenuBarIconStyle,
        geminiPercent: Double,
        claudePercent: Double,
        hasAccounts: Bool
    ) -> Presentation {
        guard hasAccounts else {
            return Presentation(image: loadBaseTemplateIcon(size: 16), title: "")
        }

        let gPct = min(max(geminiPercent.isFinite ? geminiPercent : 0, 0), 100)
        let cPct = min(max(claudePercent.isFinite ? claudePercent : 0, 0), 100)
        let gRatio = gPct / 100.0
        let cRatio = cPct / 100.0
        let bottleneckPct = min(gPct, cPct)
        let bottleneckText: String = {
            if bottleneckPct < 20 {
                let tag = gPct <= cPct ? "G" : "C"
                return " \(tag) \(AppFormatters.quotaPercent(bottleneckPct))"
            }
            return " \(AppFormatters.quotaPercent(bottleneckPct))"
        }()

        switch style {
        case .dualBars:
            return Presentation(
                image: drawDualBarsTemplate(geminiRatio: gRatio, claudeRatio: cRatio),
                title: bottleneckText
            )

        case .dualRings:
            return Presentation(
                image: drawDualRingsTemplate(geminiRatio: gRatio, claudeRatio: cRatio),
                title: bottleneckText
            )

        case .batteryCapsule:
            return Presentation(
                image: drawBatteryCapsuleTemplate(geminiRatio: gRatio, claudeRatio: cRatio),
                title: bottleneckText
            )

        case .dualPercent:
            return Presentation(
                image: loadBaseTemplateIcon(size: 15),
                title: " G \(AppFormatters.quotaPercent(gPct)) · C \(AppFormatters.quotaPercent(cPct))"
            )

        case .colorSpectrum:
            return Presentation(
                image: drawColorSpectrumImage(geminiPercent: gPct, claudePercent: cPct),
                title: bottleneckText
            )

        case .ringOnly:
            return Presentation(
                image: drawConcentricRingsTemplate(geminiRatio: gRatio, claudeRatio: cRatio),
                title: ""
            )

        case .minimalIcon:
            return Presentation(
                image: loadBaseTemplateIcon(size: 16),
                title: ""
            )
        }
    }

    static func symbolTemplateImage(_ symbolName: String, pointSize: CGFloat) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Antigravity Manager")?
            .withSymbolConfiguration(cfg)
        img?.isTemplate = true
        return img
    }

    static func loadBaseTemplateIcon(size: CGFloat) -> NSImage? {
        if let img = NSImage(named: "MenuBarIconTemplate") {
            let copy = (img.copy() as? NSImage) ?? img
            copy.size = NSSize(width: size, height: size)
            copy.isTemplate = true
            return copy
        }
        return symbolTemplateImage("a.circle.fill", pointSize: size - 2)
    }

    // 1. Classic Dual Micro-Bars (Template)
    private static func drawDualBarsTemplate(geminiRatio: Double, claudeRatio: Double) -> NSImage {
        let iconSize: CGFloat = 15
        let gap: CGFloat = 3.5
        let gaugeWidth: CGFloat = 14
        let totalWidth = iconSize + gap + gaugeWidth
        let totalHeight: CGFloat = 18
        let baseIcon = loadBaseTemplateIcon(size: iconSize)

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: false) { _ in
            if let baseIcon {
                let iconY = (totalHeight - iconSize) / 2.0
                baseIcon.draw(
                    in: NSRect(x: 0, y: iconY, width: iconSize, height: iconSize),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
            }

            let gaugeX = iconSize + gap
            let barHeight: CGFloat = 3.2
            let barSpacing: CGFloat = 2.6
            let topBarY = (totalHeight / 2.0) + (barSpacing / 2.0)
            let bottomBarY = (totalHeight / 2.0) - (barSpacing / 2.0) - barHeight

            drawMonochromeBar(x: gaugeX, y: topBarY, width: gaugeWidth, height: barHeight, ratio: geminiRatio)
            drawMonochromeBar(x: gaugeX, y: bottomBarY, width: gaugeWidth, height: barHeight, ratio: claudeRatio)
            return true
        }
        image.isTemplate = true
        return image
    }

    // 2. Side-by-Side Dual Rings (Template)
    private static func drawDualRingsTemplate(geminiRatio: Double, claudeRatio: Double) -> NSImage {
        let totalWidth: CGFloat = 31
        let totalHeight: CGFloat = 18
        let diameter: CGFloat = 13.0
        let lineWidth: CGFloat = 2.1

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: false) { _ in
            let cy = totalHeight / 2.0
            let leftCenter = NSPoint(x: 1.5 + diameter / 2.0, y: cy)
            let rightCenter = NSPoint(x: totalWidth - 1.5 - diameter / 2.0, y: cy)
            let radius = (diameter - lineWidth) / 2.0

            drawRingArc(center: leftCenter, radius: radius, lineWidth: lineWidth, ratio: geminiRatio)
            // Subtle center dot distinguishes Gemini (left) from Claude (right)
            let dotSize: CGFloat = 2.6
            NSColor.black.withAlphaComponent(0.75).setFill()
            NSBezierPath(ovalIn: NSRect(x: leftCenter.x - dotSize / 2, y: leftCenter.y - dotSize / 2, width: dotSize, height: dotSize)).fill()

            drawRingArc(center: rightCenter, radius: radius, lineWidth: lineWidth, ratio: claudeRatio)
            return true
        }
        image.isTemplate = true
        return image
    }

    // 3. Dual-Layer Battery Capsule (Template)
    private static func drawBatteryCapsuleTemplate(geminiRatio: Double, claudeRatio: Double) -> NSImage {
        let iconSize: CGFloat = 14
        let gap: CGFloat = 3.5
        let bodyW: CGFloat = 20
        let bodyH: CGFloat = 11.5
        let capW: CGFloat = 1.8
        let capGap: CGFloat = 1.0
        let totalWidth = iconSize + gap + bodyW + capGap + capW
        let totalHeight: CGFloat = 18
        let baseIcon = loadBaseTemplateIcon(size: iconSize)

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: false) { _ in
            if let baseIcon {
                baseIcon.draw(
                    in: NSRect(x: 0, y: (totalHeight - iconSize) / 2.0, width: iconSize, height: iconSize),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
            }

            let bx = iconSize + gap
            let by = (totalHeight - bodyH) / 2.0
            let shellRect = NSRect(x: bx + 0.5, y: by + 0.5, width: bodyW - 1.0, height: bodyH - 1.0)
            let shellPath = NSBezierPath(roundedRect: shellRect, xRadius: 3.0, yRadius: 3.0)
            shellPath.lineWidth = 1.15
            NSColor.black.withAlphaComponent(0.62).setStroke()
            shellPath.stroke()

            // Positive terminal nub
            let capH: CGFloat = 4.5
            let capRect = NSRect(x: bx + bodyW + capGap, y: (totalHeight - capH) / 2.0, width: capW, height: capH)
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: capRect, xRadius: 0.9, yRadius: 0.9).fill()

            // Dual inner bars
            let insetX = bx + 2.5
            let innerW = bodyW - 5.0
            let barH: CGFloat = 2.6
            let topY = by + bodyH - 2.3 - barH
            let botY = by + 2.3
            drawMonochromeBar(x: insetX, y: topY, width: innerW, height: barH, ratio: geminiRatio)
            drawMonochromeBar(x: insetX, y: botY, width: innerW, height: barH, ratio: claudeRatio)
            return true
        }
        image.isTemplate = true
        return image
    }

    // 4. Semantic Color Spectrum Bars (Full-Color Retina, Non-Template)
    private static func drawColorSpectrumImage(geminiPercent: Double, claudePercent: Double) -> NSImage {
        let iconSize: CGFloat = 15
        let gap: CGFloat = 4.0
        let gaugeWidth: CGFloat = 16
        let totalWidth = iconSize + gap + gaugeWidth
        let totalHeight: CGFloat = 18
        let appIcon = AppIconResolver.namedNormalized("HostIconApp") ?? AppIconResolver.namedNormalized("BrandMark")

        let gColor = semanticNSColor(percent: geminiPercent, base: NSColor(calibratedRed: 0.22, green: 0.58, blue: 1.0, alpha: 1.0))
        let cColor = semanticNSColor(percent: claudePercent, base: NSColor(calibratedRed: 0.92, green: 0.49, blue: 0.35, alpha: 1.0))

        let image = NSImage(size: NSSize(width: totalWidth, height: totalHeight), flipped: false) { _ in
            if let appIcon {
                appIcon.draw(
                    in: NSRect(x: 0, y: (totalHeight - iconSize) / 2.0, width: iconSize, height: iconSize),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
            } else {
                let badgeRect = NSRect(x: 0.5, y: 1.5, width: 14, height: 14)
                let grad = NSGradient(
                    starting: NSColor(calibratedRed: 0.42, green: 0.35, blue: 0.96, alpha: 1),
                    ending: NSColor(calibratedRed: 0.92, green: 0.38, blue: 0.64, alpha: 1)
                )
                grad?.draw(in: NSBezierPath(ovalIn: badgeRect), angle: -45)
            }

            let gx = iconSize + gap
            let barH: CGFloat = 3.6
            let spacing: CGFloat = 2.8
            let topY = (totalHeight / 2.0) + (spacing / 2.0)
            let botY = (totalHeight / 2.0) - (spacing / 2.0) - barH

            drawColoredBar(x: gx, y: topY, width: gaugeWidth, height: barH, ratio: geminiPercent / 100.0, fill: gColor)
            drawColoredBar(x: gx, y: botY, width: gaugeWidth, height: barH, ratio: claudePercent / 100.0, fill: cColor)
            return true
        }
        image.isTemplate = false
        return image
    }

    // 5. Concentric Dual-Pool Ring Only (Apple Watch Activity-Ring inspired, Ultra-Compact Template)
    private static func drawConcentricRingsTemplate(geminiRatio: Double, claudeRatio: Double) -> NSImage {
        let size: CGFloat = 18
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            let center = NSPoint(x: size / 2.0, y: size / 2.0)
            // Outer ring: Gemini
            drawRingArc(center: center, radius: 7.0, lineWidth: 2.1, ratio: geminiRatio)
            // Inner ring: Claude
            drawRingArc(center: center, radius: 3.7, lineWidth: 1.8, ratio: claudeRatio)
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - Vector Primitives

    private static func drawMonochromeBar(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, ratio: Double) {
        let trackRect = NSRect(x: x, y: y, width: width, height: height)
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: height / 2, yRadius: height / 2)
        NSColor.black.withAlphaComponent(0.26).setFill()
        trackPath.fill()

        if ratio > 0.01 {
            let fillW = min(width, max(height, width * CGFloat(ratio)))
            let fillRect = NSRect(x: x, y: y, width: fillW, height: height)
            NSColor.black.setFill()
            NSBezierPath(roundedRect: fillRect, xRadius: height / 2, yRadius: height / 2).fill()
        }
    }

    private static func drawColoredBar(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, ratio: Double, fill: NSColor) {
        let trackRect = NSRect(x: x, y: y, width: width, height: height)
        NSColor(calibratedWhite: 0.52, alpha: 0.34).setFill()
        NSBezierPath(roundedRect: trackRect, xRadius: height / 2, yRadius: height / 2).fill()

        if ratio > 0.01 {
            let fillW = min(width, max(height, width * CGFloat(ratio)))
            let fillRect = NSRect(x: x, y: y, width: fillW, height: height)
            fill.setFill()
            NSBezierPath(roundedRect: fillRect, xRadius: height / 2, yRadius: height / 2).fill()
        }
    }

    private static func drawRingArc(center: NSPoint, radius: CGFloat, lineWidth: CGFloat, ratio: Double) {
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360, clockwise: false)
        track.lineWidth = lineWidth
        NSColor.black.withAlphaComponent(0.24).setStroke()
        track.stroke()

        let clamped = min(max(ratio, 0), 1)
        guard clamped > 0.01 else { return }

        let startAngle: CGFloat = 90
        let sweep = max(12, 360 * CGFloat(clamped))
        let endAngle = startAngle - sweep
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
        arc.lineWidth = lineWidth
        arc.lineCapStyle = .round
        NSColor.black.setStroke()
        arc.stroke()
    }

    private static func semanticNSColor(percent: Double, base: NSColor) -> NSColor {
        if percent < 15 {
            return NSColor(calibratedRed: 0.96, green: 0.30, blue: 0.34, alpha: 1.0)
        }
        if percent < 30 {
            return NSColor(calibratedRed: 0.98, green: 0.64, blue: 0.16, alpha: 1.0)
        }
        return base
    }
}

// MARK: - Non-Lazy Two-Column Bento Grid (Exact Heights, Smooth Scroll)

struct TwoColumnBentoGrid<Item, ID: Hashable, Cell: View>: View {
    let items: [Item]
    let id: KeyPath<Item, ID>
    var spacing: CGFloat = 10
    @ViewBuilder let cell: (Item) -> Cell

    private struct RowID: Hashable {
        let index: Int
        let leading: ID
        let trailing: ID?
    }

    private var rows: [(id: RowID, leading: Item, trailing: Item?)] {
        stride(from: 0, to: items.count, by: 2).map { start in
            let trailing = start + 1 < items.count ? items[start + 1] : nil
            return (
                id: RowID(
                    index: start,
                    leading: items[start][keyPath: id],
                    trailing: trailing?[keyPath: id]
                ),
                leading: items[start],
                trailing: trailing
            )
        }
    }

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(rows, id: \.id) { row in
                HStack(alignment: .top, spacing: spacing) {
                    cell(row.leading)
                        .frame(maxWidth: .infinity)
                    if let trailing = row.trailing {
                        cell(trailing)
                            .frame(maxWidth: .infinity)
                    } else {
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .frame(height: 0)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }
}

// MARK: - Footer Action Pill & Circular Icon Buttons

struct ClaudeBarActionButton: View {
    let icon: String
    let label: String
    var isLoading: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)

        Button(action: action) {
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 13, height: 13)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                }

                Text(label)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .fixedSize()
            }
            .foregroundStyle(isHovered && !isLoading ? Color.white : palette.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7.5)
            .background {
                if isHovered && !isLoading {
                    Capsule().fill(palette.accentGradient)
                } else {
                    Capsule().fill(palette.controlFill)
                }
            }
            .overlay(
                Capsule()
                    .stroke(isHovered && !isLoading ? Color.clear : palette.controlBorder, lineWidth: 1)
            )
            .shadow(
                color: isHovered && !isLoading ? palette.pinkHot.opacity(0.32) : palette.cardShadow.opacity(0.65),
                radius: isHovered && !isLoading ? 8 : 3,
                y: 2
            )
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .onHover { isHovered = $0 }
    }
}

struct ClaudeBarIconButton: View {
    let icon: String
    var destructiveOnHover: Bool = false
    let helpText: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)

        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(
                    isHovered
                        ? (destructiveOnHover ? palette.statusCritical : palette.textPrimary)
                        : palette.textSecondary
                )
                .frame(width: 32, height: 32)
                .background(
                    Circle().fill(isHovered ? palette.controlHoverFill : palette.controlFill)
                )
                .overlay(
                    Circle().stroke(
                        isHovered && destructiveOnHover
                            ? palette.statusCritical.opacity(0.45)
                            : palette.controlBorder,
                        lineWidth: 1
                    )
                )
                .shadow(color: palette.cardShadow.opacity(0.65), radius: 3, y: 2)
                .scaleEffect(isHovered ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { isHovered = $0 }
    }
}
