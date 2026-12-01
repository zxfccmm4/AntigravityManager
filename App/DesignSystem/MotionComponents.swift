import SwiftUI

// MARK: - Quiet Neutral Native Canvas (Zero Gradients, Zero Idle GPU Cost)

struct PrecisionCanvasBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        AppleTokens.canvasBackground(colorScheme)
            .ignoresSafeArea()
    }
}

// MARK: - Subtle First-Appearance Entrance (No Scale Distortion, Respects Reduce Motion)

struct StaggeredEntranceModifier: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 4)
            .onAppear {
                guard !appeared else { return }
                let delay = min(Double(index) * 0.018, 0.09)
                withAnimation(.easeOut(duration: 0.18).delay(delay)) {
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

// MARK: - Crisp Tactile Press Style (Magnetic Click Feel, 120ms)

struct TactilePressButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.985

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

// MARK: - Precision Neutral Segmented Switcher (Zero Glare, Sliding Hairline Thumb)

struct PrecisionSegmentedControl<Option: Identifiable & Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var symbol: ((Option) -> String)?
    var compact: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var thumbNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(.spring(duration: 0.22, bounce: 0.08)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 4.5) {
                        if let sym = symbol?(option) {
                            Image(systemName: sym)
                                .font(.system(size: compact ? 10.5 : 11.5, weight: .medium))
                        }
                        Text(title(option))
                            .font(.system(size: compact ? 11.5 : 12, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .padding(.horizontal, compact ? 9 : 11)
                    .padding(.vertical, compact ? 4.5 : 5.5)
                    .frame(maxWidth: compact ? .infinity : nil)
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(AppleTokens.surfaceBackground(colorScheme))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(colorScheme == .dark ? 0.22 : 0.045), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "precisionSegmentThumb", in: thumbNamespace)
                    }
                }
            }
        }
        .padding(2.5)
        .background(
            AppleTokens.elevatedSurface(colorScheme),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(AppleTokens.subtleHairline(colorScheme), lineWidth: 0.75)
        )
    }
}
