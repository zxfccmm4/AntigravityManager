import AntigravityCore
import SwiftUI

// MARK: - Zero-GeometryReader Vector Capsule Progress Bar (Locked 120fps)

private struct CapsuleProgressFillShape: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(progress, 0), 1)
        guard clamped > 0.001, rect.width > 0, rect.height > 0 else {
            return Path()
        }
        let fillW = max(rect.height, rect.width * clamped)
        let fillRect = CGRect(x: rect.minX, y: rect.minY, width: min(rect.width, fillW), height: rect.height)
        return Path(roundedRect: fillRect, cornerRadius: rect.height / 2)
    }
}

struct CapsuleProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 6

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.primary.opacity(0.08))
            CapsuleProgressFillShape(progress: clamped)
                .fill(tint.gradient)
        }
        .frame(height: height)
        .animation(.spring(duration: 0.42, bounce: 0.12), value: clamped)
    }
}

// MARK: - Shared 5h / 7d Dual-Window Quota Panel (iOS 26 Concentric Well + Real Model Icons)

struct DualWindowQuotaView: View {
    let pool: ModelPoolIconView.Pool
    let poolName: String
    let tint: Color
    let snapshot: DualPoolWindowSnapshot
    var compact: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let panelShape = ConcentricRectangle(corners: .concentric(minimum: compact ? 12 : 14), isUniform: true)

        VStack(alignment: .leading, spacing: compact ? 6.5 : 8) {
            HStack(spacing: 7) {
                ModelPoolIconView(pool: pool, size: compact ? 17 : 20)
                Text(poolName)
                    .font(compact ? .caption.weight(.semibold) : .footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                if let eff = snapshot.effectivePercent {
                    Text("\(Int(eff.rounded()))%")
                        .font(.system(size: compact ? 13 : 14.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AppleTokens.quotaColor(for: eff))
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Text("—")
                        .font(.system(size: compact ? 13 : 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.tertiary)
                }
            }

            WindowQuotaRow(
                tag: "5h",
                percent: snapshot.fiveHourPercent,
                resetISO: snapshot.fiveHourResetTime,
                fallbackTint: tint,
                compact: compact
            )

            WindowQuotaRow(
                tag: "7d",
                percent: snapshot.weeklyPercent,
                resetISO: snapshot.weeklyResetTime,
                fallbackTint: tint,
                compact: compact
            )
        }
        .padding(.horizontal, compact ? 10 : 12)
        .padding(.vertical, compact ? 8.5 : 10.5)
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.035),
            in: panelShape
        )
        .overlay(
            panelShape.stroke(
                Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.065),
                lineWidth: 0.6
            )
        )
    }
}

struct WindowQuotaRow: View {
    let tag: String
    let percent: Double?
    let resetISO: String?
    let fallbackTint: Color
    let compact: Bool

    var body: some View {
        let healthColor = percent.map { AppleTokens.quotaColor(for: $0) }

        HStack(spacing: compact ? 6 : 8) {
            Text(tag)
                .font(.system(size: compact ? 9.5 : 10, weight: .bold, design: .monospaced))
                .foregroundStyle(healthColor ?? .secondary)
                .frame(width: compact ? 24 : 26, height: compact ? 16 : 18)
                .background((healthColor ?? .secondary).opacity(0.14), in: Capsule())

            CapsuleProgressBar(
                progress: (percent ?? 0) / 100.0,
                tint: healthColor ?? fallbackTint.opacity(0.35),
                height: compact ? 5.5 : 6.5
            )

            Text(percent.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.system(size: compact ? 11 : 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(healthColor ?? .secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: compact ? 36 : 40, alignment: .trailing)

            Text(AppFormatters.countdown(fromISO: resetISO) ?? "—")
                .font(.system(size: compact ? 10 : 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: compact ? 42 : 48, alignment: .trailing)
        }
    }
}
