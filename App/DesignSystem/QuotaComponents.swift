import AntigravityCore
import SwiftUI

// MARK: - Zero-GeometryReader Precision Progress Bar (Flat Crisp Fill, Locked 120fps)

private struct PrecisionBarFillShape: Shape {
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

struct PrecisionProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 4.5

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.primary.opacity(0.085))
            PrecisionBarFillShape(progress: clamped)
                .fill(tint)
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.26), value: clamped)
    }
}

// MARK: - Clean Frameless Dual-Track Pool Readout (Overview / Inspector / Menu Bar)

struct DualTrackPoolView: View {
    let pool: ModelPoolIconView.Pool
    let poolName: String
    let tint: Color
    let snapshot: DualPoolWindowSnapshot
    var compact: Bool = false

    var body: some View {
        let fivePct = snapshot.fiveHourPercent
        let weekPct = snapshot.weeklyPercent
        let effPct = snapshot.effectivePercent
        let fiveColor = AppleTokens.poolBarColor(percent: fivePct, poolTint: tint)
        let weekColor = AppleTokens.poolBarColor(percent: weekPct, poolTint: tint.opacity(0.55))

        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            // Header: Real pool icon + pool name + single dominant tabular effective %
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                ModelPoolIconView(pool: pool, size: compact ? 15 : 17)
                    .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + 4 }
                Text(poolName)
                    .font(.system(size: compact ? 12 : 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                if let eff = effPct {
                    Text("\(Int(eff.rounded()))%")
                        .font(.system(size: compact ? 13.5 : 15, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(AppleTokens.quotaTextColor(for: eff))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text("—")
                        .font(.system(size: compact ? 13.5 : 15, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            // 5h Primary Track
            trackRow(
                tag: "5h",
                percent: fivePct,
                resetISO: snapshot.fiveHourResetTime,
                barColor: fiveColor,
                barHeight: compact ? 4 : 5
            )

            // 7d Secondary Track
            trackRow(
                tag: "7d",
                percent: weekPct,
                resetISO: snapshot.weeklyResetTime,
                barColor: weekColor,
                barHeight: compact ? 3 : 3.5
            )
        }
    }

    private func trackRow(
        tag: String,
        percent: Double?,
        resetISO: String?,
        barColor: Color,
        barHeight: CGFloat
    ) -> some View {
        HStack(spacing: 8) {
            Text(tag)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .leading)

            PrecisionProgressBar(
                progress: (percent ?? 0) / 100.0,
                tint: barColor,
                height: barHeight
            )

            Text(percent.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(AppleTokens.quotaTextColor(for: percent))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 34, alignment: .trailing)

            Text(AppFormatters.countdown(fromISO: resetISO) ?? "—")
                .font(.system(size: 10.5, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: compact ? 38 : 46, alignment: .trailing)
        }
    }
}

// MARK: - High-Density Tabular Dual-Track Cell (For Accounts Master-Detail Rows)

struct TabularDualTrackCell: View {
    let snapshot: DualPoolWindowSnapshot
    let tint: Color
    var narrow: Bool = false

    var body: some View {
        let fivePct = snapshot.fiveHourPercent
        let weekPct = snapshot.weeklyPercent
        let fiveColor = AppleTokens.poolBarColor(percent: fivePct, poolTint: tint)
        let weekColor = AppleTokens.poolBarColor(percent: weekPct, poolTint: tint.opacity(0.45))

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(fivePct.map { "\(Int($0.rounded()))%" } ?? "—")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(AppleTokens.quotaTextColor(for: fivePct))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if !narrow, let cd = AppFormatters.countdown(fromISO: snapshot.fiveHourResetTime) {
                    Text(cd)
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                Text("7d \(weekPct.map { "\(Int($0.rounded()))%" } ?? "—")")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            VStack(spacing: 2) {
                PrecisionProgressBar(progress: (fivePct ?? 0) / 100.0, tint: fiveColor, height: 3.5)
                if !narrow {
                    PrecisionProgressBar(progress: (weekPct ?? 0) / 100.0, tint: weekColor, height: 2)
                }
            }
        }
    }
}
