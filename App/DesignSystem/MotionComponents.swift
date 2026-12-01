import SwiftUI

// MARK: - iOS 26 / macOS 26 Living Ambient Mesh Backdrop (Refracted through Liquid Glass)

struct AmbientLiquidBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false

    var body: some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0.0, 0.0], [breathe ? 0.56 : 0.44, 0.0], [1.0, 0.0],
                [0.0, breathe ? 0.46 : 0.56], [breathe ? 0.58 : 0.42, breathe ? 0.44 : 0.56], [1.0, breathe ? 0.54 : 0.44],
                [0.0, 1.0], [breathe ? 0.44 : 0.56, 1.0], [1.0, 1.0]
            ],
            colors: colorScheme == .dark ? darkPalette : lightPalette
        )
        .ignoresSafeArea()
        .backgroundExtensionEffect()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) {
                breathe = true
            }
        }
    }

    private var lightPalette: [Color] {
        [
            Color(red: 0.93, green: 0.96, blue: 1.00),
            Color(red: 0.96, green: 0.95, blue: 1.00),
            Color(red: 0.92, green: 0.97, blue: 0.99),

            Color(red: 0.95, green: 0.97, blue: 0.99),
            Color(red: 0.98, green: 0.96, blue: 0.95),
            Color(red: 0.93, green: 0.96, blue: 1.00),

            Color(red: 0.94, green: 0.96, blue: 0.98),
            Color(red: 0.96, green: 0.97, blue: 0.99),
            Color(red: 0.93, green: 0.98, blue: 0.97)
        ]
    }

    private var darkPalette: [Color] {
        [
            Color(red: 0.07, green: 0.09, blue: 0.15),
            Color(red: 0.10, green: 0.08, blue: 0.16),
            Color(red: 0.06, green: 0.10, blue: 0.14),

            Color(red: 0.08, green: 0.09, blue: 0.13),
            Color(red: 0.11, green: 0.09, blue: 0.12),
            Color(red: 0.07, green: 0.09, blue: 0.14),

            Color(red: 0.06, green: 0.07, blue: 0.10),
            Color(red: 0.08, green: 0.08, blue: 0.11),
            Color(red: 0.06, green: 0.09, blue: 0.11)
        ]
    }
}

// MARK: - Staggered Apple Spring Entrance Modifier

struct StaggeredEntranceModifier: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 14)
            .scaleEffect(appeared || reduceMotion ? 1.0 : 0.975)
            .onAppear {
                guard !appeared else { return }
                let delay = min(Double(index) * 0.04, 0.36)
                withAnimation(.spring(duration: 0.50, bounce: 0.18).delay(delay)) {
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
            .scaleEffect(configuration.isPressed ? 0.976 : 1.0)
            .brightness(configuration.isPressed ? -0.02 : 0)
            .animation(.spring(duration: 0.22, bounce: 0.28), value: configuration.isPressed)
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
                    withAnimation(.spring(duration: 0.34, bounce: 0.22)) {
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
                            .shadow(color: Color.accentColor.opacity(0.28), radius: 6, y: 2)
                            .matchedGeometryEffect(id: "activeSegment", in: thumbNamespace)
                    }
                }
            }
        }
        .padding(3.5)
        .glassEffect(.regular, in: .capsule)
    }
}

// MARK: - Apple Activity / Health Dual-Ring Quota Gauge (Animated Trim)

struct DualRingQuotaGauge: View {
    let geminiPercent: Double?
    let claudePercent: Double?
    var size: CGFloat = 78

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
        let outerWidth: CGFloat = size * 0.115
        let innerSize: CGFloat = size - outerWidth * 2.75

        ZStack {
            // Outer Track + Gemini Ring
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
                .shadow(color: AppleTokens.geminiTint.opacity(0.28), radius: 4, y: 1)

            // Inner Track + Claude Ring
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
                .shadow(color: AppleTokens.claudeTint.opacity(0.28), radius: 4, y: 1)

            // Center Readout
            VStack(spacing: -1) {
                if let avg = averagePercent {
                    Text("\(avg)%")
                        .font(.system(size: size * 0.21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(avg)))
                        .foregroundStyle(.primary)
                    Text("均值")
                        .font(.system(size: size * 0.11, weight: .medium))
                        .foregroundStyle(.secondary)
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
        withAnimation(.spring(duration: 0.72, bounce: 0.18)) {
            animatedGemini = g
            animatedClaude = c
        }
    }
}
