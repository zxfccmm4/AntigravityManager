import AntigravityCore
import SwiftUI

// MARK: - iOS 26 / macOS 26 Luminous Liquid Glass Card Surface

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
        cornerRadius: CGFloat = 22,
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
                    shape.fill(.regularMaterial)

                    if let glow = accentGlow ?? accentBorder {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    glow.opacity(colorScheme == .dark ? 0.12 : 0.08),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    } else {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.05 : 0.55),
                                    Color.white.opacity(colorScheme == .dark ? 0.01 : 0.16)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
                .shadow(
                    color: .black.opacity(shadowOpacity),
                    radius: isHovered && interactive ? 18 : 10,
                    y: isHovered && interactive ? 8 : 4
                )
            }
            .overlay {
                shape.strokeBorder(specularRimGradient, lineWidth: accentBorder != nil || (isHovered && interactive) ? 1.1 : 0.8)
            }
            .containerShape(shape)
            .offset(y: isHovered && interactive ? -2 : 0)
            .scaleEffect(isHovered && interactive ? 1.006 : 1.0)
            .animation(.spring(duration: 0.28, bounce: 0.22), value: isHovered)
            .onHover { hovering in
                if interactive {
                    isHovered = hovering
                }
            }
    }

    private var shadowOpacity: Double {
        if colorScheme == .dark {
            return isHovered && interactive ? 0.34 : 0.22
        }
        return isHovered && interactive ? 0.10 : 0.05
    }

    private var specularRimGradient: LinearGradient {
        if let accentBorder {
            return LinearGradient(
                colors: [
                    accentBorder.opacity(isHovered && interactive ? 0.62 : 0.42),
                    Color.white.opacity(colorScheme == .dark ? 0.14 : 0.45),
                    accentBorder.opacity(0.18)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        if isHovered && interactive {
            return LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.45),
                    Color.white.opacity(colorScheme == .dark ? 0.20 : 0.72),
                    Color.accentColor.opacity(0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? 0.22 : 0.85),
                Color.white.opacity(colorScheme == .dark ? 0.05 : 0.25),
                Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)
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
                    .strokeBorder(.white.opacity(0.26), lineWidth: 0.5)
            )
            .shadow(color: tint.opacity(0.24), radius: 4, y: 2)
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
            .padding(.horizontal, 8.5)
            .padding(.vertical, 3.5)
            .background(color.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.22), lineWidth: 0.5))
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

    var body: some View {
        let initial = email.first.map { String($0).uppercased() } ?? "A"
        let tint: Color = restricted ? .red : AppleTokens.tierColor(for: tier)

        Text(initial)
            .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.15), in: Circle())
            .overlay(Circle().strokeBorder(tint.opacity(0.32), lineWidth: 0.85))
    }
}

// MARK: - Live Pulsing Status Indicator

struct LivePulseDot: View {
    let color: Color
    let pulsing: Bool
    var size: CGFloat = 7

    @State private var animatePulse = false

    var body: some View {
        ZStack {
            if pulsing {
                Circle()
                    .fill(color.opacity(0.34))
                    .frame(width: size * 2.2, height: size * 2.2)
                    .scaleEffect(animatePulse ? 1.35 : 0.72)
                    .opacity(animatePulse ? 0.0 : 0.85)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: animatePulse)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.2, height: size * 2.2)
        .onAppear { animatePulse = pulsing }
        .onChange(of: pulsing) { _, next in animatePulse = next }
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
        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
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
                        ? .regular.tint(.accentColor).interactive()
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
            .animation(.spring(duration: 0.36, bounce: 0.20), value: isSwitching)
        }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
    }
}

// MARK: - Brand Mark Image Helper

struct BrandMarkIcon: View {
    var size: CGFloat = 24

    var body: some View {
        if let nsImage = NSImage(named: "HostIconApp") ?? NSImage(named: "BrandMark") {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.12), radius: size * 0.12, y: size * 0.04)
        } else {
            Image(systemName: "bolt.circle.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.accentColor)
                .frame(width: size, height: size)
        }
    }
}
