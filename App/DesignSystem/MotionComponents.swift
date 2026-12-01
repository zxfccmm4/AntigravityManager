import SwiftUI

// MARK: - iOS 26 / macOS 26 Static High-FPS Ambient Backdrop (Zero Idle GPU Redraw)

struct AmbientLiquidBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark ? darkGradient : lightGradient,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [
                    Color.blue.opacity(colorScheme == .dark ? 0.14 : 0.08),
                    .clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 560
            )

            RadialGradient(
                colors: [
                    Color.indigo.opacity(colorScheme == .dark ? 0.12 : 0.06),
                    .clear
                ],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 520
            )
        }
        .drawingGroup(opaque: true)
        .ignoresSafeArea()
        .backgroundExtensionEffect()
    }

    private var lightGradient: [Color] {
        [
            Color(red: 0.945, green: 0.962, blue: 0.992),
            Color(red: 0.960, green: 0.966, blue: 0.985),
            Color(red: 0.940, green: 0.968, blue: 0.982)
        ]
    }

    private var darkGradient: [Color] {
        [
            Color(red: 0.075, green: 0.088, blue: 0.135),
            Color(red: 0.082, green: 0.084, blue: 0.115),
            Color(red: 0.065, green: 0.078, blue: 0.105)
        ]
    }
}

// MARK: - Lightweight Snappy Entrance Modifier (Zero Scale Rasterization)

struct StaggeredEntranceModifier: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 8)
            .onAppear {
                guard !appeared else { return }
                let delay = min(Double(index) * 0.025, 0.15)
                withAnimation(.easeOut(duration: 0.24).delay(delay)) {
                    appeared = true
                }
            }
    }
}

extension View {
    func staggeredEntrance(index: Int) -> some View {
        modifier(StaggeredEntranceModifier(index: index))
    }
}

// MARK: - Tactile Apple Spring Press Button Style

struct TactileCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.spring(duration: 0.18, bounce: 0.2), value: configuration.isPressed)
    }
}

// MARK: - iOS 26 Morphing Liquid Glass Segmented Control

struct LiquidGlassSegmentedControl<Option: Identifiable & Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var symbol: ((Option) -> String)?
    var compact: Bool = false

    @Namespace private var thumbNamespace

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(.spring(duration: 0.28, bounce: 0.18)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let sym = symbol?(option) {
                            Image(systemName: sym)
                                .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                        }
                        Text(title(option))
                            .font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.84))
                    .padding(.horizontal, compact ? 10 : 13)
                    .padding(.vertical, compact ? 5.5 : 6.5)
                    .frame(maxWidth: compact ? .infinity : nil)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Color.accentColor.gradient)
                            .overlay(
                                Capsule()
                                    .strokeBorder(.white.opacity(0.28), lineWidth: 0.6)
                            )
                            .matchedGeometryEffect(id: "activeSegment", in: thumbNamespace)
                    }
                }
            }
        }
        .padding(3.5)
        .glassEffect(.regular, in: .capsule)
    }
}

// MARK: - Apple Activity / Health Dual-Ring Quota Gauge (Lightweight Vector Trim)

struct DualRingQuotaGauge: View {
    let geminiPercent: Double?
    let claudePercent: Double?
    var size: CGFloat = 78
    var showSubtitle: Bool = true

    @State private var animatedGemini: Double = 0
    @State private var animatedClaude: Double = 0

    private var averagePercent: Int? {
        switch (geminiPercent, claudePercent) {
        case let (g?, c?): return Int(((g + c) / 2.0).rounded())
        case let (g?, nil): return Int(g.rounded())
        case let (nil, c?): return Int(c.rounded())
        case (nil, nil): return nil
        }
    }

    var body: some View {
        let outerWidth: CGFloat = max(4, size * 0.115)
        let innerSize: CGFloat = size - outerWidth * 2.75

        ZStack {
            Circle()
                .stroke(AppleTokens.geminiTint.opacity(0.15), lineWidth: outerWidth)
            Circle()
                .trim(from: 0, to: animatedGemini)
                .stroke(
                    AngularGradient(
                        colors: [.cyan, .blue, .indigo],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: outerWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            Circle()
                .stroke(AppleTokens.claudeTint.opacity(0.16), lineWidth: outerWidth)
                .frame(width: innerSize, height: innerSize)
            Circle()
                .trim(from: 0, to: animatedClaude)
                .stroke(
                    AngularGradient(
                        colors: [.orange, AppleTokens.claudeTint, .pink],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: outerWidth, lineCap: .round)
                )
                .frame(width: innerSize, height: innerSize)
                .rotationEffect(.degrees(-90))

            VStack(spacing: -1) {
                if let avg = averagePercent {
                    Text("\(avg)%")
                        .font(.system(size: size * (showSubtitle ? 0.21 : 0.25), weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    if showSubtitle {
                        Text("均值")
                            .font(.system(size: size * 0.11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("—")
                        .font(.system(size: size * 0.22, weight: .bold, design: .rounded))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(width: size, height: size)
        .onAppear { syncRings() }
        .onChange(of: geminiPercent) { _, _ in syncRings() }
        .onChange(of: claudePercent) { _, _ in syncRings() }
    }

    private func syncRings() {
        let g = min(max((geminiPercent ?? 0) / 100.0, 0), 1)
        let c = min(max((claudePercent ?? 0) / 100.0, 0), 1)
        withAnimation(.spring(duration: 0.48, bounce: 0.14)) {
            animatedGemini = g
            animatedClaude = c
        }
    }
}
