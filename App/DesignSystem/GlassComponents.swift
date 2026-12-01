import AntigravityCore
import SwiftUI

// MARK: - Precision Neutral Hairline Surface (Zero Pastel Glow, Crisp 12pt Geometry)

struct PrecisionSurface<Content: View>: View {
    var cornerRadius: CGFloat
    var padding: EdgeInsets
    var interactive: Bool
    var isSelected: Bool
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    init(
        cornerRadius: CGFloat = 12,
        padding: EdgeInsets = EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18),
        interactive: Bool = false,
        isSelected: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.interactive = interactive
        self.isSelected = isSelected
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(AppleTokens.surfaceBackground(colorScheme))
            )
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: isSelected ? 1.25 : 0.85)
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.0 : (isHovered && interactive ? 0.055 : 0.025)),
                radius: isHovered && interactive ? 6 : 2,
                y: isHovered && interactive ? 2 : 1
            )
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { hovering in
                if interactive { isHovered = hovering }
            }
    }

    private var borderColor: Color {
        if isSelected {
            return colorScheme == .dark ? Color.white.opacity(0.32) : Color.black.opacity(0.28)
        }
        if isHovered && interactive {
            return colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.16)
        }
        return AppleTokens.hairline(colorScheme)
    }
}

// MARK: - Matte High-Contrast Primary & Hairline Secondary Buttons

struct MattePrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 12.5, weight: .semibold))
            .foregroundStyle(AppleTokens.primaryActionText(colorScheme))
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 6 : 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(AppleTokens.primaryActionFill(colorScheme))
                    .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1.0) : 0.35)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

struct HairlineSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.vertical, compact ? 5.5 : 7.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed ? AppleTokens.selectedSurface(colorScheme) : AppleTokens.elevatedSurface(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
            )
            .opacity(isEnabled ? 1.0 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

// MARK: - 1px Hairline Divider & Section Title

struct HairlineDivider: View {
    @Environment(\.colorScheme) private var colorScheme
    var vertical: Bool = false

    var body: some View {
        Rectangle()
            .fill(AppleTokens.hairline(colorScheme))
            .frame(width: vertical ? 0.75 : nil, height: vertical ? nil : 0.75)
    }
}

struct SectionBarHeader: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

// MARK: - Restrained Monochrome Tier Badge & Status Pill

struct TierPillBadge: View {
    let tier: SubscriptionTier
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(tier.rawValue)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: tier == .ultra ? 0 : 0.75)
            )
            .lineLimit(1)
            .fixedSize()
    }

    private var foregroundColor: Color {
        switch tier {
        case .ultra:
            return AppleTokens.primaryActionText(colorScheme)
        case .pro, .enterprise:
            return .primary
        case .free:
            return .secondary
        }
    }

    private var backgroundColor: Color {
        switch tier {
        case .ultra:
            return AppleTokens.primaryActionFill(colorScheme)
        case .pro, .enterprise:
            return AppleTokens.elevatedSurface(colorScheme)
        case .free:
            return Color.clear
        }
    }

    private var borderColor: Color {
        switch tier {
        case .ultra:
            return .clear
        case .pro, .enterprise:
            return AppleTokens.hairline(colorScheme)
        case .free:
            return AppleTokens.subtleHairline(colorScheme)
        }
    }
}

struct SemanticMicroPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .lineLimit(1)
            .fixedSize()
    }
}

// MARK: - Quiet Neutral Account Monogram

struct AccountMonogramView: View {
    let email: String
    let restricted: Bool
    var size: CGFloat = 30
    var isActive: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let initial = email.first.map { String($0).uppercased() } ?? "A"

        ZStack(alignment: .bottomTrailing) {
            Text(initial)
                .font(.system(size: size * 0.43, weight: .semibold, design: .rounded))
                .foregroundStyle(restricted ? AppleTokens.critical : Color.primary)
                .frame(width: size, height: size)
                .background(
                    restricted
                        ? AppleTokens.critical.opacity(0.10)
                        : AppleTokens.elevatedSurface(colorScheme),
                    in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .strokeBorder(
                            restricted ? AppleTokens.critical.opacity(0.32) : AppleTokens.hairline(colorScheme),
                            lineWidth: 0.75
                        )
                )

            if isActive && !restricted {
                Circle()
                    .fill(AppleTokens.healthy)
                    .frame(width: max(7, size * 0.24), height: max(7, size * 0.24))
                    .overlay(
                        Circle()
                            .strokeBorder(AppleTokens.surfaceBackground(colorScheme), lineWidth: 1.5)
                    )
                    .offset(x: 2, y: 2)
            }
        }
    }
}

// MARK: - Static Crisp Status Dot (Zero Idle Redraw)

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 6.5

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

// MARK: - macOS 26 Native Liquid Glass Toast HUD

struct LiquidGlassToastHUD: View {
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(toast.tone.color)
            Text(toast.message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
    }
}

// MARK: - Brand Mark Image Helper

struct BrandMarkIcon: View {
    var size: CGFloat = 22

    var body: some View {
        if let nsImage = AppIconResolver.namedNormalized("HostIconApp") ?? AppIconResolver.namedNormalized("BrandMark") {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "bolt.circle.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.primary)
                .frame(width: size, height: size)
        }
    }
}
