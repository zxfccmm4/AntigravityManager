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
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedRange: TelemetryRange = .today
    @State private var perspective: Perspective = .models
    @State private var snapshot: TelemetrySnapshot = .empty(range: .today)
    @State private var isLoading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerControls
                framelessKPIStrip

                VStack(alignment: .leading, spacing: 10) {
                    SectionBarHeader(
                        title: "24 小时用量分布",
                        detail: "高亮显示峰值时段，悬停可查任意小时详情"
                    )
                    PrecisionSurface(cornerRadius: 12) {
                        HourlyTokenChartView(buckets: snapshot.hourlyBuckets)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionBarHeader(title: "多维明细")
                        PrecisionSegmentedControl(
                            options: Perspective.allCases,
                            selection: $perspective,
                            title: \.rawValue,
                            compact: true
                        )
                        .frame(maxWidth: 340)
                    }

                    PrecisionSurface(
                        cornerRadius: 12,
                        padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
                    ) {
                        breakdownContent
                            .id(perspective)
                            .transition(.opacity)
                    }
                    .animation(.easeOut(duration: 0.14), value: perspective)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .navigationTitle("遥测")
        .task(id: selectedRange) {
            await reloadTelemetry()
        }
    }

    // MARK: - Top Controls

    private var headerControls: some View {
        HStack(spacing: 10) {
            PrecisionSegmentedControl(
                options: TelemetryRange.allCases,
                selection: $selectedRange,
                title: \.displayName,
                compact: false
            )

            Spacer()

            Menu {
                ForEach(TelemetryPosterTheme.allCases) { theme in
                    Button("导出 \(theme.rawValue) 海报 (1280×720@2x)") {
                        if TelemetryReportExporter.copyAndSavePoster(snapshot: snapshot, theme: theme) {
                            store.showToast("已复制 Retina 遥测海报到剪贴板", symbol: "photo.fill", tone: .success)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11))
                    Text("导出海报")
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(
                    AppleTokens.elevatedSurface(colorScheme),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(AppleTokens.hairline(colorScheme), lineWidth: 0.75)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            Button {
                Task { await reloadTelemetry() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .symbolEffect(.rotate, isActive: isLoading)
                    Text("刷新")
                }
            }
            .buttonStyle(HairlineSecondaryButtonStyle(compact: true))
            .disabled(isLoading)
        }
    }

    // MARK: - Frameless 4-Column Hairline KPI Strip

    private var framelessKPIStrip: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                kpiColumn(
                    label: "总 Token",
                    value: AppFormatters.compactCount(snapshot.totalTokens),
                    footnote: "入 \(AppFormatters.compactCount(snapshot.totalInputTokens)) · 出 \(AppFormatters.compactCount(snapshot.totalOutputTokens))"
                )

                HairlineDivider(vertical: true).frame(height: 44)

                kpiColumn(
                    label: "缓存命中率",
                    value: String(format: "%.1f%%", snapshot.cacheHitRate),
                    footnote: "复用 \(AppFormatters.compactCount(snapshot.totalCacheTokens))"
                )

                HairlineDivider(vertical: true).frame(height: 44)

                kpiColumn(
                    label: "平均速率",
                    value: String(format: "%.1f tok/s", snapshot.avgTps),
                    footnote: "TTFT \(snapshot.avgTtftMs) ms"
                )

                HairlineDivider(vertical: true).frame(height: 44)

                kpiColumn(
                    label: "会话轮次",
                    value: "\(snapshot.totalTurns)",
                    footnote: "扫描 \(snapshot.scannedFiles) 份日志"
                )
            }
            .padding(.vertical, 8)

            HairlineDivider()
                .padding(.top, 8)
        }
    }

    private func kpiColumn(label: String, value: String, footnote: String) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(footnote)
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Breakdown Content

    @ViewBuilder
    private var breakdownContent: some View {
        switch perspective {
        case .models:
            if snapshot.models.isEmpty {
                emptyPlaceholder("当前时间范围暂无模型用量记录")
            } else {
                let maxT = max(1, snapshot.models.first?.totalTokens ?? 1)
                VStack(spacing: 0) {
                    ForEach(Array(snapshot.models.prefix(20).enumerated()), id: \.element.id) { idx, m in
                        if idx > 0 { HairlineDivider().padding(.vertical, 8) }
                        TelemetryProgressRow(
                            title: m.model,
                            subtitle: String(format: "缓存 %.1f%% · 均值 %.1f tok/s (峰值 %.1f) · %llu 轮", m.cacheHitRate, m.avgTps, m.peakTps, m.turns),
                            trailing: AppFormatters.compactCount(m.totalTokens),
                            ratio: Double(m.totalTokens) / Double(maxT),
                            tint: m.model.lowercased().contains("claude") ? AppleTokens.claudeTint : AppleTokens.geminiTint
                        )
                    }
                }
            }

        case .tools:
            if snapshot.tools.isEmpty {
                emptyPlaceholder("当前时间范围暂无 Agent 工具调用记录")
            } else {
                let maxC = max(1, snapshot.tools.first?.calls ?? 1)
                VStack(spacing: 0) {
                    ForEach(Array(snapshot.tools.prefix(20).enumerated()), id: \.element.id) { idx, t in
                        if idx > 0 { HairlineDivider().padding(.vertical, 8) }
                        TelemetryProgressRow(
                            title: t.name,
                            subtitle: t.errors > 0 ? "异常 \(t.errors) 次" : "执行正常",
                            trailing: "\(t.calls) 次",
                            ratio: Double(t.calls) / Double(maxC),
                            tint: t.errors > 0 ? AppleTokens.warning : Color.primary.opacity(0.45)
                        )
                    }
                }
            }

        case .workspaces:
            if snapshot.workspaces.isEmpty {
                emptyPlaceholder("当前时间范围暂无工作区会话记录")
            } else {
                let maxW = max(1, snapshot.workspaces.first?.totalTokens ?? 1)
                VStack(spacing: 0) {
                    ForEach(Array(snapshot.workspaces.prefix(20).enumerated()), id: \.element.id) { idx, w in
                        if idx > 0 { HairlineDivider().padding(.vertical, 8) }
                        TelemetryProgressRow(
                            title: "会话组 \(w.workspace)",
                            subtitle: "\(w.sessions) 个会话 · \(w.turns) 轮 · 主力 \(w.topModel)",
                            trailing: AppFormatters.compactCount(w.totalTokens),
                            ratio: Double(w.totalTokens) / Double(maxW),
                            tint: AppleTokens.geminiTint
                        )
                    }
                }
            }

        case .ledger:
            if snapshot.recentTurns.isEmpty {
                emptyPlaceholder("当前时间范围暂无实时流水记录")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(snapshot.recentTurns.prefix(50).enumerated()), id: \.element.id) { idx, turn in
                        if idx > 0 { HairlineDivider().padding(.vertical, 8) }
                        TelemetryProgressRow(
                            title: turn.model,
                            subtitle: String(format: "%@ · 缓存 %.1f%% · %.1f tok/s", turn.timeLabel, turn.cacheHitRate, turn.tps),
                            trailing: AppFormatters.compactCount(turn.totalTokens),
                            ratio: turn.cacheHitRate / 100.0,
                            tint: AppleTokens.healthy
                        )
                    }
                }
            }
        }
    }

    private func emptyPlaceholder(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5))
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

private struct TelemetryProgressRow: View {
    let title: String
    let subtitle: String
    let trailing: String
    let ratio: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(trailing)
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
            }
            PrecisionProgressBar(progress: ratio, tint: tint, height: 3.5)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
