import AntigravityCore
import SwiftUI

// MARK: - Smooth Spring Capsule Progress Bar

struct CapsuleProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 6

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                if clamped > 0.001 {
                    Capsule()
                        .fill(tint.gradient)
                        .frame(width: max(height, proxy.size.width * clamped))
                }
            }
        }
        .frame(height: height)
        .animation(.spring(duration: 0.42, bounce: 0.12), value: clamped)
    }
}

// MARK: - Shared 5h / 7d Dual-Window Quota Panel (Used in Dashboard, Accounts, Detail, & MenuBar)

struct DualWindowQuotaView: View {
    let poolName: String
    let symbol: String
    let tint: Color
    let snapshot: DualPoolWindowSnapshot
    var compact: Bool = false

    var body: some View {
        let panelShape = ConcentricRectangle(corners: .concentric(minimum: compact ? 10 : 12), isUniform: true)

        VStack(alignment: .leading, spacing: compact ? 6 : 7) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(poolName)
                    .font(compact ? .caption.weight(.semibold) : .footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                if let eff = snapshot.effectivePercent {
                    Text("\(Int(eff.rounded()))%")
                        .font(.system(size: compact ? 12.5 : 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: eff))
                        .foregroundStyle(AppleTokens.quotaColor(for: eff))
                } else {
                    Text("—")
                        .font(.system(size: compact ? 12.5 : 14, weight: .bold, design: .rounded))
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
        .padding(.vertical, compact ? 8 : 10)
        .background(AppleTokens.nestedSurface, in: panelShape)
        .overlay(panelShape.stroke(AppleTokens.hairline, lineWidth: 0.5))
    }
}

private struct WindowQuotaRow: View {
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
                .background((healthColor ?? .secondary).opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

            CapsuleProgressBar(
                progress: (percent ?? 0) / 100.0,
                tint: healthColor ?? fallbackTint.opacity(0.35),
                height: compact ? 5.5 : 6.5
            )

            Text(percent.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.system(size: compact ? 11 : 12, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(healthColor ?? .secondary)
                .frame(width: compact ? 33 : 36, alignment: .trailing)

            Text(AppFormatters.countdown(fromISO: resetISO) ?? "—")
                .font(.system(size: compact ? 10 : 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: compact ? 42 : 48, alignment: .trailing)
                .lineLimit(1)
        }
    }
}
