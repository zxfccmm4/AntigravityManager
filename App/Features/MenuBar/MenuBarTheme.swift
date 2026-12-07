import AntigravityCore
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

// MARK: - Email Privacy Masking (ClaudeBar PrivacyEye Style)

enum MenuBarEmailMask {
    static func format(_ email: String, masked: Bool) -> String {
        guard masked else { return email }
        let parts = email.split(separator: "@", maxSplits: 1)
        guard parts.count == 2 else {
            return email.prefix(2) + "•••"
        }
        let local = parts[0]
        let domain = parts[1]
        let head = local.prefix(min(2, local.count))
        return "\(head)•••@\(domain)"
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

// MARK: - Gradient Progress Bar (ClaudeBar Style)

struct ClaudeBarGradientBar: View {
    let fraction: Double
    let gradient: LinearGradient
    var height: CGFloat = 5.5

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = MenuBarPalette(colorScheme: colorScheme)
        let clamped = min(max(fraction, 0), 1)

        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.progressTrack)

                if clamped > 0.002, geo.size.width > 0 {
                    Capsule()
                        .fill(gradient)
                        .frame(width: min(geo.size.width, max(height, geo.size.width * clamped)))
                }
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: clamped)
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
