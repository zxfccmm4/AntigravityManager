import AntigravityCore
import SwiftUI

// MARK: - High-FPS iOS 26 / macOS 26 Luminous Frosted Card Surface (Zero Live Blur Overdraw in ScrollViews)

struct AppleSurfaceCard<Content: View>: View {
    var accentBorder: Color?
    var accentGlow: Color?
    var interactive: Bool
    var cornerRadius: CGFloat
    var padding: EdgeInsets
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    init(
        accentBorder: Color? = nil,
        accentGlow: Color? = nil,
        interactive: Bool = false,
        cornerRadius: CGFloat = 20,
        padding: EdgeInsets = EdgeInsets(top: 15, leading: 17, bottom: 15, trailing: 17),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.accentBorder = accentBorder
        self.accentGlow = accentGlow
        self.interactive = interactive
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(baseSurfaceColor)
                    if let glow = accentGlow ?? accentBorder {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    glow.opacity(colorScheme == .dark ? 0.11 : 0.065),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                shape.strokeBorder(specularRimGradient, lineWidth: accentBorder != nil || (isHovered && interactive) ? 1.0 : 0.75)
            }
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.22 : (isHovered && interactive ? 0.075 : 0.04)),
                radius: isHovered && interactive ? 10 : 5,
                y: isHovered && interactive ? 4 : 2
            )
            .containerShape(shape)
            .animation(.easeOut(duration: 0.16), value: isHovered)
            .onHover { hovering in
                if interactive {
                    isHovered = hovering
                }
            }
    }

    private var baseSurfaceColor: Color {
        if colorScheme == .dark {
            return isHovered && interactive
                ? Color(white: 0.165, opacity: 0.88)
                : Color(white: 0.135, opacity: 0.82)
        }
        return isHovered && interactive
            ? Color.white.opacity(0.88)
            : Color.white.opacity(0.76)
    }

    private var specularRimGradient: LinearGradient {
        if let accentBorder {
            return LinearGradient(
                colors: [
                    accentBorder.opacity(isHovered && interactive ? 0.58 : 0.40),
                    Color.white.opacity(colorScheme == .dark ? 0.14 : 0.55),
                    accentBorder.opacity(0.18)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        if isHovered && interactive {
            return LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.42),
                    Color.white.opacity(colorScheme == .dark ? 0.20 : 0.75),
                    Color.accentColor.opacity(0.15)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? 0.18 : 0.85),
                Color.white.opacity(colorScheme == .dark ? 0.04 : 0.30),
                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Section Header

struct AppleSectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Squircle Icon Tile (iOS 26 / macOS 26 Settings Style)

struct IconSquircleTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .fill(tint.gradient)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .strokeBorder(.white.opacity(0.24), lineWidth: 0.5)
            )
    }
}

// MARK: - Semantic Capsule Badge

struct SemanticCapsuleBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.13), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.20), lineWidth: 0.5))
            .lineLimit(1)
            .fixedSize()
    }
}

// MARK: - Account Monogram Avatar

struct AccountMonogramView: View {
    let email: String
    let tier: SubscriptionTier
    let restricted: Bool
    var size: CGFloat = 36
    var isActive: Bool = false

    var body: some View {
        let initial = email.first.map { String($0).uppercased() } ?? "A"
        let tint: Color = restricted ? .red : AppleTokens.tierColor(for: tier)

        ZStack(alignment: .bottomTrailing) {
            Text(initial)
                .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(tint.opacity(0.14), in: Circle())
                .overlay(Circle().strokeBorder((isActive ? Color.green : tint).opacity(isActive ? 0.65 : 0.30), lineWidth: isActive ? 1.5 : 0.85))

            if isActive && !restricted {
                Circle()
                    .fill(Color.green)
                    .frame(width: max(8, size * 0.25), height: max(8, size * 0.25))
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                    .offset(x: 1, y: 1)
            }
        }
    }
}

// MARK: - Lightweight Static Luminous Status Indicator (Zero Idle 120Hz Redraw)

struct LivePulseDot: View {
    let color: Color
    let pulsing: Bool
    var size: CGFloat = 7

    var body: some View {
        ZStack {
            if pulsing {
                Circle()
                    .fill(color.opacity(0.26))
                    .frame(width: size * 1.9, height: size * 1.9)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 1.9, height: size * 1.9)
    }
}

// MARK: - iOS 26 / macOS 26 Liquid Glass Toast HUD

struct LiquidGlassToastHUD: View {
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.symbol)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(toast.tone.color)
                .symbolEffect(.bounce, value: toast.id)
            Text(toast.message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .glassEffect(.regular.tint(toast.tone.color.opacity(0.14)), in: .capsule)
        .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
    }
}

// MARK: - iOS 26 / macOS 26 Morphing Liquid Glass Floating Quick-Action Dock

struct LiquidGlassQuickDock: View {
    let canSmartSwitch: Bool
    let isRefreshing: Bool
    let isSwitching: Bool
    let onSmartSwitch: () -> Void
    let onRefresh: () -> Void
    let onAddAccount: () -> Void

    @Namespace private var dockNamespace
    @State private var smartBounce = 0

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    smartBounce += 1
                    onSmartSwitch()
                } label: {
                    HStack(spacing: 6) {
                        if isSwitching {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: "bolt.fill")
                                .symbolEffect(.bounce, value: smartBounce)
                        }
                        Text(isSwitching ? "正在热切…" : "智能热切")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .buttonStyle(TactileCardButtonStyle())
                .foregroundStyle(canSmartSwitch ? Color.white : Color.secondary)
                .glassEffect(
                    canSmartSwitch
                        ? .regular.tint(.blue).interactive()
                        : .regular,
                    in: .capsule
                )
                .glassEffectID("smartSwitch", in: dockNamespace)
                .glassEffectTransition(.matchedGeometry)
                .disabled(!canSmartSwitch || isSwitching)
                .help("一键智能热切至全部宿主 (⇧⌘S)")

                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13.5, weight: .semibold))
                        .symbolEffect(.rotate, isActive: isRefreshing)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(TactileCardButtonStyle())
                .glassEffect(.regular.interactive(), in: .circle)
                .glassEffectID("refresh", in: dockNamespace)
                .disabled(isRefreshing)
                .help("刷新全部配额与宿主状态 (⌘R)")

                Button(action: onAddAccount) {
                    Image(systemName: "plus")
                        .font(.system(size: 14.5, weight: .semibold))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(TactileCardButtonStyle())
                .glassEffect(.regular.interactive(), in: .circle)
                .glassEffectID("add", in: dockNamespace)
                .help("添加 Google 账号 (⌘N)")
            }
            .padding(5)
            .animation(.spring(duration: 0.30, bounce: 0.16), value: isSwitching)
        }
        .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
    }
}

// MARK: - Brand Mark Image Helper

struct BrandMarkIcon: View {
    var size: CGFloat = 24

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
