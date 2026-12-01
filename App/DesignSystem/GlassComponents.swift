import AntigravityCore
import SwiftUI

// MARK: - Apple Native Concentric Content Card (macOS 26 HIG Content Layer)

struct AppleSurfaceCard<Content: View>: View {
    var accentBorder: Color?
    var interactive: Bool
    var padding: EdgeInsets
    @ViewBuilder let content: () -> Content

    @State private var isHovered = false

    init(
        accentBorder: Color? = nil,
        interactive: Bool = false,
        padding: EdgeInsets = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.accentBorder = accentBorder
        self.interactive = interactive
        self.padding = padding
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape
                    .fill(AppleTokens.cardSurface)
                    .shadow(
                        color: .black.opacity(isHovered && interactive ? 0.08 : 0.03),
                        radius: isHovered && interactive ? 10 : 4,
                        y: isHovered && interactive ? 4 : 1
                    )
            }
            .overlay {
                shape
                    .strokeBorder(borderColor, lineWidth: borderWidth)
            }
            .containerShape(shape)
            .scaleEffect(isHovered && interactive ? 1.006 : 1.0)
            .animation(.spring(duration: 0.24, bounce: 0.16), value: isHovered)
            .onHover { hovering in
                if interactive {
                    isHovered = hovering
                }
            }
    }

    private var borderColor: Color {
        if let accentBorder {
            return accentBorder.opacity(isHovered && interactive ? 0.52 : 0.34)
        }
        return isHovered && interactive ? Color.accentColor.opacity(0.28) : AppleTokens.hairline
    }

    private var borderWidth: CGFloat {
        if accentBorder != nil || (isHovered && interactive) {
            return 1.0
        }
        return 0.5
    }
}

// MARK: - Section Header

struct AppleSectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.weight(.semibold))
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

// MARK: - Squircle Icon Tile (macOS Settings Style)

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
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(tint.gradient)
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
            .background(color.opacity(0.14), in: Capsule())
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
            .background(tint.opacity(0.14), in: Circle())
            .overlay(Circle().strokeBorder(tint.opacity(0.28), lineWidth: 0.75))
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
                    .fill(color.opacity(0.32))
                    .frame(width: size * 2.1, height: size * 2.1)
                    .scaleEffect(animatePulse ? 1.25 : 0.7)
                    .opacity(animatePulse ? 0.0 : 0.8)
                    .animation(.easeOut(duration: 1.5).repeatForever(autoreverses: false), value: animatePulse)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.1, height: size * 2.1)
        .onAppear { animatePulse = pulsing }
        .onChange(of: pulsing) { _, next in animatePulse = next }
    }
}

// MARK: - macOS 26 Liquid Glass Toast HUD

struct LiquidGlassToastHUD: View {
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: toast.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(toast.tone.color)
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular.tint(toast.tone.color.opacity(0.12)), in: .capsule)
        .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
    }
}

// MARK: - macOS 26 Liquid Glass Floating Quick-Action Dock

struct LiquidGlassQuickDock: View {
    let canSmartSwitch: Bool
    let isRefreshing: Bool
    let isSwitching: Bool
    let onSmartSwitch: () -> Void
    let onRefresh: () -> Void
    let onAddAccount: () -> Void

    @Namespace private var dockNamespace

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                Button(action: onSmartSwitch) {
                    Label("智能热切", systemImage: isSwitching ? "bolt.badge.clock.fill" : "bolt.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .foregroundStyle(canSmartSwitch ? Color.white : Color.secondary)
                .glassEffect(
                    canSmartSwitch
                        ? .regular.tint(.accentColor).interactive()
                        : .regular,
                    in: .capsule
                )
                .glassEffectID("smartSwitch", in: dockNamespace)
                .disabled(!canSmartSwitch || isSwitching)
                .help("一键智能热切至全部宿主 (⇧⌘S)")

                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13.5, weight: .semibold))
                        .symbolEffect(.rotate, isActive: isRefreshing)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .glassEffectID("refresh", in: dockNamespace)
                .disabled(isRefreshing)
                .help("刷新全部配额与宿主状态 (⌘R)")

                Button(action: onAddAccount) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .glassEffectID("add", in: dockNamespace)
                .help("添加 Google 账号 (⌘N)")
            }
            .padding(5)
        }
        .shadow(color: .black.opacity(0.10), radius: 14, y: 6)
    }
}

// MARK: - Brand Mark Image Helper

struct BrandMarkIcon: View {
    var size: CGFloat = 24

    var body: some View {
        if let nsImage = NSImage(named: "BrandMark") {
            Image(nsImage: nsImage)
                .resizable()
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
