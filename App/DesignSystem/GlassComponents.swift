import AntigravityCore
import SwiftUI

// MARK: - Apple Native Inset Grouped Surface (Matches macOS System Settings & Activity Monitor)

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
            .background(shape.fill(AppleTokens.surfaceBackground))
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: isSelected ? 1.5 : 0.75)
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.0 : (isHovered && interactive ? 0.05 : 0.025)),
                radius: isHovered && interactive ? 5 : 2,
                y: isHovered && interactive ? 2 : 1
            )
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { hovering in
                if interactive { isHovered = hovering }
            }
    }

    private var borderColor: Color {
        if isSelected {
            return Color.accentColor.opacity(0.65)
        }
        if isHovered && interactive {
            return Color.primary.opacity(colorScheme == .dark ? 0.22 : 0.16)
        }
        return AppleTokens.hairline
    }
}

// MARK: - 1px Native Hairline Divider & Section Title

struct HairlineDivider: View {
    var vertical: Bool = false

    var body: some View {
        Rectangle()
            .fill(AppleTokens.hairline)
            .frame(width: vertical ? 0.75 : nil, height: vertical ? nil : 0.75)
    }
}

struct SectionBarHeader: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

// MARK: - Apple-Style Semantic Tier & Status Pills

struct TierPillBadge: View {
    let tier: SubscriptionTier

    var body: some View {
        Text(tier.rawValue)
            .font(.caption2.weight(.semibold).monospaced())
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(backgroundColor, in: Capsule())
            .lineLimit(1)
            .fixedSize()
    }

    private var foregroundColor: Color {
        switch tier {
        case .ultra: return Color.accentColor
        case .pro: return .primary
        case .enterprise: return .teal
        case .free: return .secondary
        }
    }

    private var backgroundColor: Color {
        switch tier {
        case .ultra: return Color.accentColor.opacity(0.14)
        case .pro: return AppleTokens.elevatedSurface
        case .enterprise: return Color.teal.opacity(0.13)
        case .free: return Color.primary.opacity(0.04)
        }
    }
}

struct SemanticMicroPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
            .lineLimit(1)
            .fixedSize()
    }
}

// MARK: - Apple Contacts-Style Circular Account Monogram

struct AccountMonogramView: View {
    let email: String
    let restricted: Bool
    var size: CGFloat = 30
    var isActive: Bool = false
    var masked: Bool = false

    var body: some View {
        let initial = email.first.map { String($0).uppercased() } ?? "A"

        ZStack(alignment: .bottomTrailing) {
            Group {
                if masked {
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.42, weight: .semibold))
                } else {
                    Text(initial)
                        .font(.system(size: size * 0.44, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(restricted ? AppleTokens.critical : (isActive ? Color.accentColor : Color.primary))
            .frame(width: size, height: size)
            .background(
                restricted
                    ? AppleTokens.critical.opacity(0.12)
                    : (isActive ? Color.accentColor.opacity(0.12) : AppleTokens.elevatedSurface),
                in: Circle()
            )
            .contentTransition(.opacity)

            if isActive && !restricted {
                Circle()
                    .fill(AppleTokens.healthy)
                    .frame(width: max(7.5, size * 0.25), height: max(7.5, size * 0.25))
                    .overlay(
                        Circle()
                            .strokeBorder(AppleTokens.surfaceBackground, lineWidth: 1.5)
                    )
                    .offset(x: 1, y: 1)
            }
        }
    }
}

// MARK: - Apple Tinted Squircle Feature Badge (Aligned with Tamio & macOS System Settings)

struct AppleFeatureBadge: View {
    let systemImage: String
    let tint: Color
    var size: CGFloat = 30

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let radius = size * 0.275
        Image(systemName: systemImage)
            .font(.system(size: size * 0.46, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                tint.opacity(colorScheme == .dark ? 0.20 : 0.13),
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(tint.opacity(colorScheme == .dark ? 0.26 : 0.15), lineWidth: 0.6)
            )
    }
}

// MARK: - Native Grouped Section Card (Shared by Settings & About)

struct SettingsGroupedSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }

            VStack(spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppleTokens.surfaceBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(AppleTokens.hairline, lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineSpacing(2)
                    .padding(.horizontal, 6)
            }
        }
    }
}

struct SettingsInteractiveRow<Content: View>: View {
    var action: (() -> Void)?
    @ViewBuilder let content: () -> Content

    @State private var isHovered = false

    var body: some View {
        if let action {
            Button(action: action) {
                rowContent
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
        } else {
            rowContent
                .onHover { isHovered = $0 }
        }
    }

    private var rowContent: some View {
        content()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovered && action != nil ? AppleTokens.hoverSurface : Color.clear)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

// MARK: - Static Crisp Status Dot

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
                .font(.callout.weight(.medium))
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
                .foregroundStyle(Color.accentColor)
                .frame(width: size, height: size)
        }
    }
}
