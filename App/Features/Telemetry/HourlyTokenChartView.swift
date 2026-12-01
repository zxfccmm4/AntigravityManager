import AntigravityCore
import SwiftUI

/// Precision 24h Bar Chart: all baseline hours stay calm neutral gray;
/// ONLY the peak hour or hovered/focused hour lights up in crisp cobalt blue.
struct HourlyTokenChartView: View {
    let buckets: [HourlyTelemetryBucket]

    @Environment(\.colorScheme) private var colorScheme
    @State private var focusedHour: Int?
    private let maxBarHeight: CGFloat = 136

    private var peakHour: Int? {
        guard let peak = buckets.max(by: { $0.totalTokens < $1.totalTokens }), peak.totalTokens > 0 else {
            return nil
        }
        return peak.hour
    }

    private var maxTokens: UInt64 {
        max(1, buckets.map(\.totalTokens).max() ?? 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(calloutSummary)
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        AppleTokens.elevatedSurface(colorScheme),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(AppleTokens.subtleHairline(colorScheme), lineWidth: 0.75)
                    )

                Spacer()

                HStack(spacing: 12) {
                    legendItem(color: AppleTokens.geminiTint, label: "峰值 / 焦点")
                    legendItem(color: Color.primary.opacity(0.20), label: "常规时段")
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(buckets) { bucket in
                    let isHighlighted = (focusedHour == bucket.hour) || (focusedHour == nil && peakHour == bucket.hour)
                    let isDimmed = focusedHour != nil && focusedHour != bucket.hour
                    let totalRatio = Double(bucket.totalTokens) / Double(maxTokens)
                    let barHeight: CGFloat = bucket.totalTokens > 0 ? max(5, maxBarHeight * totalRatio) : 3

                    VStack(spacing: 6) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                                .frame(height: maxBarHeight)

                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isHighlighted ? AppleTokens.geminiTint : Color.primary.opacity(bucket.totalTokens > 0 ? 0.18 : 0.06))
                                .frame(height: barHeight)
                        }
                        .frame(maxWidth: 20)

                        Text(bucket.hour % 6 == 0 ? String(format: "%02d", bucket.hour) : " ")
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(isHighlighted ? .primary : .tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(isDimmed ? 0.45 : 1.0)
                    .animation(.easeOut(duration: 0.12), value: focusedHour)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if hovering {
                            focusedHour = bucket.hour
                        } else if focusedHour == bucket.hour {
                            focusedHour = nil
                        }
                    }
                    .onTapGesture {
                        focusedHour = (focusedHour == bucket.hour) ? nil : bucket.hour
                    }
                }
            }
        }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
        }
    }

    private var calloutSummary: String {
        if let hour = focusedHour, let b = buckets.first(where: { $0.hour == hour }) {
            let cachePct = b.totalTokens > 0 ? (Double(b.cacheTokens) / Double(b.totalTokens) * 100.0) : 0
            return String(
                format: "%02d:00–%02d:59  ·  总消耗 %@  ·  缓存 %.0f%%  ·  %llu 轮",
                hour, hour,
                AppFormatters.compactCount(b.totalTokens),
                cachePct,
                b.turns
            )
        }
        if let peak = buckets.max(by: { $0.totalTokens < $1.totalTokens }), peak.totalTokens > 0 {
            return String(
                format: "峰值时段 %02d:00 (%@)  ·  悬停或点击柱条查看小时明细",
                peak.hour,
                AppFormatters.compactCount(peak.totalTokens)
            )
        }
        return "24 小时用量分布 · 暂无本地记录"
    }
}

/// Compact 24h sparkbar for MenuBarPopoverView (single-peak accent, calm neutral baseline).
struct Mini24hSparkbarView: View {
    let buckets: [HourlyTelemetryBucket]
    var barHeight: CGFloat = 60

    private var peakHour: Int? {
        guard let peak = buckets.max(by: { $0.totalTokens < $1.totalTokens }), peak.totalTokens > 0 else {
            return nil
        }
        return peak.hour
    }

    private var maxTokens: UInt64 {
        max(1, buckets.map(\.totalTokens).max() ?? 1)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(buckets) { bucket in
                let ratio = Double(bucket.totalTokens) / Double(maxTokens)
                let h: CGFloat = bucket.totalTokens > 0 ? max(4, barHeight * ratio) : 2.5
                let isPeak = peakHour == bucket.hour

                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(Color.primary.opacity(0.045))
                            .frame(height: barHeight)
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(isPeak ? AppleTokens.geminiTint : Color.primary.opacity(bucket.totalTokens > 0 ? 0.22 : 0.06))
                            .frame(height: h)
                    }
                    Text(bucket.hour % 6 == 0 ? String(format: "%02d", bucket.hour) : " ")
                        .font(.system(size: 8.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}
