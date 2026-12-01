import AntigravityCore
import SwiftUI

/// Interactive 24h Apple Screen Time style bar chart with iOS 26 Liquid Glass Inspector Callout & staggered grow-in.
struct HourlyTokenChartView: View {
    let buckets: [HourlyTelemetryBucket]

    @State private var focusedHour: Int?
    @State private var hasAppeared = false
    private let maxBarHeight: CGFloat = 142

    private var maxTokens: UInt64 {
        max(1, buckets.map(\.totalTokens).max() ?? 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(calloutSummary)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6.5)
                    .glassEffect(.regular, in: .capsule)
                    .animation(.spring(duration: 0.28, bounce: 0.14), value: focusedHour)

                Spacer()

                HStack(spacing: 12) {
                    legendItem(color: .blue, label: "总消耗")
                    legendItem(color: .green, label: "缓存复用")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(buckets) { bucket in
                    let isSelected = focusedHour == bucket.hour
                    let isDimmed = focusedHour != nil && !isSelected
                    let totalRatio = Double(bucket.totalTokens) / Double(maxTokens)
                    let cacheRatio = Double(bucket.cacheTokens) / Double(maxTokens)
                    let totalHeight: CGFloat = hasAppeared
                        ? (bucket.totalTokens > 0 ? max(6, maxBarHeight * totalRatio) : 4)
                        : 4
                    let cacheHeight: CGFloat = hasAppeared
                        ? (bucket.cacheTokens > 0 ? min(totalHeight, max(4, maxBarHeight * cacheRatio)) : 0)
                        : 0

                    VStack(spacing: 6) {
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                                .frame(height: maxBarHeight)

                            Capsule()
                                .fill(Color.blue.gradient)
                                .frame(height: totalHeight)
                                .shadow(color: isSelected ? .blue.opacity(0.35) : .clear, radius: 6, y: 1)

                            if cacheHeight > 0 {
                                Capsule()
                                    .fill(Color.green.gradient)
                                    .frame(height: cacheHeight)
                            }
                        }
                        .frame(maxWidth: 22)
                        .animation(
                            .spring(duration: 0.56, bounce: 0.18).delay(Double(bucket.hour) * 0.012),
                            value: totalHeight
                        )

                        Text(bucket.hour % 6 == 0 ? String(format: "%02d", bucket.hour) : " ")
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(isDimmed ? 0.36 : 1.0)
                    .scaleEffect(isSelected ? CGSize(width: 1.10, height: 1.04) : CGSize(width: 1, height: 1), anchor: .bottom)
                    .animation(.spring(duration: 0.24, bounce: 0.22), value: focusedHour)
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
        .onAppear {
            hasAppeared = true
        }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
        }
    }

    private var calloutSummary: String {
        if let hour = focusedHour, let b = buckets.first(where: { $0.hour == hour }) {
            let cachePct = b.totalTokens > 0 ? (Double(b.cacheTokens) / Double(b.totalTokens) * 100.0) : 0
            return String(
                format: "%02d:00–%02d:59  ·  总消耗 %@  ·  缓存复用 %@ (%.0f%%)  ·  %llu 轮",
                hour, hour,
                AppFormatters.compactCount(b.totalTokens),
                AppFormatters.compactCount(b.cacheTokens),
                cachePct,
                b.turns
            )
        }
        if let peak = buckets.max(by: { $0.totalTokens < $1.totalTokens }), peak.totalTokens > 0 {
            return String(
                format: "峰值时段 %02d:00 (%@)  ·  悬停或点击柱条检视任意小时",
                peak.hour,
                AppFormatters.compactCount(peak.totalTokens)
            )
        }
        return "全天 24 小时分布 · 蓝色为总消耗，绿色为缓存复用"
    }
}

/// Compact 24h sparkbar shared with MenuBarPopoverView.
struct Mini24hSparkbarView: View {
    let buckets: [HourlyTelemetryBucket]
    var barHeight: CGFloat = 68

    private var maxTokens: UInt64 {
        max(1, buckets.map(\.totalTokens).max() ?? 1)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(buckets) { bucket in
                let ratio = Double(bucket.totalTokens) / Double(maxTokens)
                let h: CGFloat = bucket.totalTokens > 0 ? max(5, barHeight * ratio) : 3

                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        Capsule()
                            .fill(Color.primary.opacity(0.06))
                            .frame(height: barHeight)
                        Capsule()
                            .fill(Color.blue.gradient)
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
