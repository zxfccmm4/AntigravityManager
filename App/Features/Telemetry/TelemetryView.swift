import AntigravityCore
import SwiftUI

struct TelemetryView: View {
    private enum Perspective: String, CaseIterable, Identifiable {
        case models = "模型排行"
        case tools = "工具调用"
        case workspaces = "工作区"
        case ledger = "实时流水"

        var id: String { rawValue }
    }

    @Environment(AppStore.self) private var store
    @State private var selectedRange: TelemetryRange = .today
    @State private var perspective: Perspective = .models
    @State private var snapshot: TelemetrySnapshot = .empty(range: .today)
    @State private var isLoading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                headerControls
                kpiGrid

                VStack(alignment: .leading, spacing: 10) {
                    AppleSectionHeader(
                        title: "24 小时用量分布",
                        subtitle: "悬停或点击任意时段柱条可检视详细消耗与缓存命中率"
                    )
                    AppleSurfaceCard(cornerRadius: 22) {
                        HourlyTokenChartView(buckets: snapshot.hourlyBuckets)
                    }
                    .staggeredEntrance(index: 4)
                }

                VStack(alignment: .leading, spacing: 10) {
                    AppleSectionHeader(title: "多维明细分析")
                    AppleSurfaceCard(
                        cornerRadius: 22,
                        padding: EdgeInsets(top: 15, leading: 17, bottom: 15, trailing: 17)
                    ) {
                        VStack(alignment: .leading, spacing: 16) {
                            LiquidGlassSegmentedControl(
                                options: Perspective.allCases,
                                selection: $perspective,
                                title: \.rawValue,
                                compact: true
                            )

                            breakdownContent
                                .id(perspective)
                                .transition(.blurReplace)
                        }
                        .animation(.spring(duration: 0.30, bounce: 0.14), value: perspective)
                    }
                    .staggeredEntrance(index: 5)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 92)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .navigationTitle("遥测")
        .task(id: selectedRange) {
            await reloadTelemetry()
        }
    }

    private var headerControls: some View {
        HStack(spacing: 12) {
            LiquidGlassSegmentedControl(
                options: TelemetryRange.allCases,
                selection: $selectedRange,
                title: \.displayName,
                compact: false
            )

            Spacer()

            Menu {
                ForEach(TelemetryPosterTheme.allCases) { theme in
                    Button("导出 \(theme.rawValue) 海报 (1280×720)") {
                        if TelemetryReportExporter.copyAndSavePoster(snapshot: snapshot, theme: theme) {
                            store.showToast("已复制 1280×720 遥测海报到剪贴板", symbol: "photo.fill", tone: .success)
                        }
                    }
                }
            } label: {
                Label("导出海报", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.glass)
            .controlSize(.small)

            Button {
                Task { await reloadTelemetry() }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: isLoading)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .disabled(isLoading)
        }
    }

    private var kpiGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 190, maximum: 320), spacing: 14)],
            spacing: 14
        ) {
            TelemetryKPICard(
                title: "总 Token",
                symbol: "sum",
                tint: .blue,
                value: AppFormatters.compactCount(snapshot.totalTokens),
                footnote: "输入 \(AppFormatters.compactCount(snapshot.totalInputTokens)) · 输出 \(AppFormatters.compactCount(snapshot.totalOutputTokens))"
            )
            .staggeredEntrance(index: 0)

            TelemetryKPICard(
                title: "缓存命中率",
                symbol: "bolt.shield.fill",
                tint: .green,
                value: String(format: "%.1f%%", snapshot.cacheHitRate),
                footnote: "缓存复用 \(AppFormatters.compactCount(snapshot.totalCacheTokens))"
            )
            .staggeredEntrance(index: 1)

            TelemetryKPICard(
                title: "生成速率",
                symbol: "speedometer",
                tint: .orange,
                value: String(format: "%.1f tok/s", snapshot.avgTps),
                footnote: "平均 TTFT \(snapshot.avgTtftMs) ms"
            )
            .staggeredEntrance(index: 2)

            TelemetryKPICard(
                title: "会话轮次",
                symbol: "bubble.left.and.text.bubble.right.fill",
                tint: .purple,
                value: "\(snapshot.totalTurns)",
                footnote: "扫描 \(snapshot.scannedFiles) 个本地日志"
            )
            .staggeredEntrance(index: 3)
        }
    }

    @ViewBuilder
    private var breakdownContent: some View {
        switch perspective {
        case .models:
            if snapshot.models.isEmpty {
                emptyPlaceholder("当前时间范围暂无模型用量记录")
            } else {
                let maxT = max(1, snapshot.models.first?.totalTokens ?? 1)
                VStack(spacing: 13) {
                    ForEach(snapshot.models.prefix(20)) { m in
                        TelemetryProgressRow(
                            title: m.model,
                            subtitle: String(format: "缓存 %.1f%% · 均值 %.1f tok/s (峰值 %.1f) · %llu 轮", m.cacheHitRate, m.avgTps, m.peakTps, m.turns),
                            trailing: AppFormatters.compactCount(m.totalTokens),
                            ratio: Double(m.totalTokens) / Double(maxT),
                            tint: m.model.lowercased().contains("claude") ? AppleTokens.claudeTint : .blue
                        )
                    }
                }
            }

        case .tools:
            if snapshot.tools.isEmpty {
                emptyPlaceholder("当前时间范围暂无 Agent 工具调用记录")
            } else {
                let maxC = max(1, snapshot.tools.first?.calls ?? 1)
                VStack(spacing: 13) {
                    ForEach(snapshot.tools.prefix(20)) { t in
                        TelemetryProgressRow(
                            title: t.name,
                            subtitle: t.errors > 0 ? "异常 \(t.errors) 次" : "执行正常",
                            trailing: "\(t.calls) 次",
                            ratio: Double(t.calls) / Double(maxC),
                            tint: t.errors > 0 ? .orange : .indigo
                        )
                    }
                }
            }

        case .workspaces:
            if snapshot.workspaces.isEmpty {
                emptyPlaceholder("当前时间范围暂无工作区会话记录")
            } else {
                let maxW = max(1, snapshot.workspaces.first?.totalTokens ?? 1)
                VStack(spacing: 13) {
                    ForEach(snapshot.workspaces.prefix(20)) { w in
                        TelemetryProgressRow(
                            title: "会话组 \(w.workspace)",
                            subtitle: "\(w.sessions) 个会话 · \(w.turns) 轮 · 主力 \(w.topModel)",
                            trailing: AppFormatters.compactCount(w.totalTokens),
                            ratio: Double(w.totalTokens) / Double(maxW),
                            tint: .teal
                        )
                    }
                }
            }

        case .ledger:
            if snapshot.recentTurns.isEmpty {
                emptyPlaceholder("当前时间范围暂无实时流水记录")
            } else {
                VStack(spacing: 13) {
                    ForEach(snapshot.recentTurns.prefix(50)) { turn in
                        TelemetryProgressRow(
                            title: turn.model,
                            subtitle: String(format: "%@ · 缓存 %.1f%% · %.1f tok/s", turn.timeLabel, turn.cacheHitRate, turn.tps),
                            trailing: AppFormatters.compactCount(turn.totalTokens),
                            ratio: turn.cacheHitRate / 100.0,
                            tint: .green
                        )
                    }
                }
            }
        }
    }

    private func emptyPlaceholder(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
    }

    private func reloadTelemetry() async {
        isLoading = true
        defer { isLoading = false }
        snapshot = await store.fetchTelemetry(range: selectedRange)
    }
}

private struct TelemetryKPICard: View {
    let title: String
    let symbol: String
    let tint: Color
    let value: String
    let footnote: String

    var body: some View {
        AppleSurfaceCard(
            accentGlow: tint,
            interactive: true,
            cornerRadius: 22,
            padding: EdgeInsets(top: 14, leading: 15, bottom: 14, trailing: 15)
        ) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    IconSquircleTile(symbol: symbol, tint: tint, size: 24)
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Text(value)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct TelemetryProgressRow: View {
    let title: String
    let subtitle: String
    let trailing: String
    let ratio: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(trailing)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            CapsuleProgressBar(progress: ratio, tint: tint, height: 5.5)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
