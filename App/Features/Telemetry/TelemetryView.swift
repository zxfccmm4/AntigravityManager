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
            VStack(alignment: .leading, spacing: 20) {
                headerControls
                framelessKPIStrip
                    .staggeredEntrance(index: 0)

                VStack(alignment: .leading, spacing: 10) {
                    SectionBarHeader(
                        title: "24 小时用量分布",
                        detail: "支持柱状图、趋势曲线与缓存堆叠切换，悬停查看任意时段明细"
                    )
                    PrecisionSurface(cornerRadius: 12) {
                        HourlyTokenChartView(buckets: snapshot.hourlyBuckets)
                    }
                }
                .staggeredEntrance(index: 1)

                VStack(alignment: .leading, spacing: 10) {
                    SectionBarHeader(
                        title: "结构与效能透视",
                        detail: "Token 构成环形分布与近期生成速率波动"
                    )
                    analyticsSplitStage
                }
                .staggeredEntrance(index: 2)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionBarHeader(title: "多维明细")

                        Picker("", selection: $perspective) {
                            ForEach(Perspective.allCases) { p in
                                Text(p.rawValue).tag(p)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 320)
                    }

                    PrecisionSurface(
                        cornerRadius: 12,
                        padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
                    ) {
                        breakdownContent
                            .id("\(perspective.rawValue)-\(selectedRange.rawValue)")
                            .transition(.opacity)
                    }
                    .animation(.easeOut(duration: 0.16), value: perspective)
                }
                .staggeredEntrance(index: 3)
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

    // MARK: - Top Native Controls

    private var headerControls: some View {
        HStack(spacing: 10) {
            Picker("", selection: $selectedRange) {
                ForEach(TelemetryRange.allCases) { range in
                    Text(range.displayName).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 220)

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
                Label("导出海报", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()

            Button {
                Task { await reloadTelemetry() }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: isLoading)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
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
                    footnote: "复用 \(AppFormatters.compactCount(snapshot.totalCacheTokens))",
                    ringProgress: snapshot.cacheHitRate / 100.0,
                    ringTint: AppleTokens.healthy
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

    private func kpiColumn(
        label: String,
        value: String,
        footnote: String,
        ringProgress: Double? = nil,
        ringTint: Color = AppleTokens.healthy
    ) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if let ringProgress {
                    AnimatedQuotaRingView(
                        progress: ringProgress,
                        tint: ringTint,
                        size: 24,
                        lineWidth: 3
                    )
                }
                Text(value)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(footnote)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Responsive 2-Column Animated Analytics Stage

    private var analyticsSplitStage: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                PrecisionSurface(cornerRadius: 12) {
                    TokenCompositionDonutView(snapshot: snapshot)
                }
                .frame(maxWidth: .infinity)

                PrecisionSurface(cornerRadius: 12) {
                    ThroughputTrendChartView(
                        turns: snapshot.recentTurns,
                        avgTps: snapshot.avgTps,
                        avgCacheHit: snapshot.cacheHitRate
                    )
                }
                .frame(maxWidth: .infinity)
            }
            .frame(minWidth: 740)

            VStack(spacing: 14) {
                PrecisionSurface(cornerRadius: 12) {
                    TokenCompositionDonutView(snapshot: snapshot)
                }
                PrecisionSurface(cornerRadius: 12) {
                    ThroughputTrendChartView(
                        turns: snapshot.recentTurns,
                        avgTps: snapshot.avgTps,
                        avgCacheHit: snapshot.cacheHitRate
                    )
                }
            }
        }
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
                            tint: m.model.lowercased().contains("claude") ? AppleTokens.claudeTint : AppleTokens.geminiTint,
                            index: idx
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
                            tint: t.errors > 0 ? AppleTokens.warning : Color.primary.opacity(0.45),
                            index: idx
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
                            tint: AppleTokens.geminiTint,
                            index: idx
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
                            tint: AppleTokens.healthy,
                            index: idx
                        )
                    }
                }
            }
        }
    }

    private func emptyPlaceholder(_ text: String) -> some View {
        Text(text)
            .font(.callout)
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
    var index: Int = 0

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.callout.weight(.semibold).monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(trailing)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            }
            PrecisionProgressBar(
                progress: ratio,
                tint: tint,
                height: isHovered ? 5 : 3.8,
                animateOnAppear: true,
                animationDelay: min(Double(index) * 0.025, 0.25)
            )
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHovered ? AppleTokens.hoverSurface : Color.clear)
        )
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .onHover { isHovered = $0 }
    }
}
