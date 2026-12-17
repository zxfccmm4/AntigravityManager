import AntigravityCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Pulse-style Telemetry Detail Page (modeled after Pulse's CPU detail screen):
/// - Full-width Hero Load Card with huge numeral, 4 inline stats, dot legend, and wide high-density LED Dot-Matrix Graph
/// - Middle 2-column row: Model Utilization Bars (left) + Activity Key-Value Stats (right)
/// - Bottom full-width 2-column ranked model usage list
struct TelemetrySwiftUIView: View {
    let store: AppStore
    @State private var selectedRange: TelemetryRange = .today
    @State private var snapshot: TelemetrySnapshot = .empty(range: .today)
    @State private var isLoading = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                PulsePageHeader(
                    title: "遥测",
                    subtitle: "本地零代理会话扫描 · 扫描 \(snapshot.scannedFiles) 个会话 · \(snapshot.totalTurns) 轮对话"
                ) {
                    HStack(spacing: 8) {
                        PulsePillSegmented(
                            options: TelemetryRange.allCases,
                            selection: $selectedRange,
                            label: \.displayName
                        )

                        PulseCircleButton(
                            symbol: "square.and.arrow.up",
                            helpText: "导出遥测 JSON…"
                        ) {
                            exportJSON()
                        }

                        PulseCircleButton(
                            symbol: "arrow.clockwise",
                            helpText: "重新扫描遥测数据",
                            isDisabled: isLoading
                        ) {
                            Task { await reload() }
                        }
                    }
                }
                .padding(.top, 2)

                // Hero Full-Width LED Dot-Matrix Card (like Pulse's "处理器负载")
                heroLoadCard

                // Middle 2-Column Row (like Pulse's "核心" + "活动")
                HStack(alignment: .top, spacing: 12) {
                    modelBarsCard
                        .frame(maxWidth: .infinity)
                    activityStatsCard
                        .frame(width: 320)
                }

                // Bottom Full-Width 2-Column Ranked Models Card (like Pulse's "CPU 占用最多")
                topModelsCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .background(PulseTheme.canvasBackground(scheme))
        .task(id: selectedRange) {
            await reload()
        }
    }

    // MARK: - Hero Load Card

    private var heroLoadCard: some View {
        let maxBucket = max(1, snapshot.hourlyBuckets.map(\.totalTokens).max() ?? 1)
        let primarySeries = snapshot.hourlyBuckets.map { Double($0.totalTokens) / Double(maxBucket) }
        let cacheSeries = snapshot.hourlyBuckets.map { Double($0.cacheTokens) / Double(maxBucket) }

        return PulseCard {
            VStack(alignment: .leading, spacing: 14) {
                PulseCardHeader(icon: "waveform.path.ecg", title: "Token 负载", tint: PulseTheme.blue) {
                    HStack(spacing: 12) {
                        legendDot("总消耗", color: PulseTheme.blue)
                        legendDot("缓存命中", color: PulseTheme.red)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(selectedRange.displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    HStack(alignment: .bottom, spacing: 28) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(AppFormatters.compactCount(snapshot.totalTokens))
                                .font(.system(size: 32, weight: .bold))
                                .monospacedDigit()
                            Text("tok")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 24) {
                            PulseMiniStat(label: "输入", value: AppFormatters.compactCount(snapshot.totalInputTokens))
                            PulseMiniStat(label: "输出", value: AppFormatters.compactCount(snapshot.totalOutputTokens))
                            PulseMiniStat(label: "缓存命中", value: "\(Int(snapshot.cacheHitRate.rounded()))%")
                            PulseMiniStat(label: "平均速率", value: "\(Int(snapshot.avgTps.rounded())) tok/s")
                        }
                        .frame(maxWidth: 460)

                        Spacer()
                    }
                }

                PulseDotMatrixView(
                    primaryValues: primarySeries,
                    secondaryValues: cacheSeries,
                    primaryColor: PulseTheme.blue,
                    secondaryColor: PulseTheme.red,
                    rows: 10,
                    columns: 48,
                    axisLabels: ["-24h", "-18h", "-12h", "-6h", "现在"]
                )
                .frame(height: 152)
            }
        }
    }

    // MARK: - Model Bars Card (Like Pulse's "核心" 2-Column Grid)

    private var modelBarsCard: some View {
        let geminiModels = snapshot.models.filter { !$0.model.lowercased().contains("claude") }
        let claudeModels = snapshot.models.filter { $0.model.lowercased().contains("claude") }
        let maxTok = max(1, snapshot.models.map(\.totalTokens).max() ?? 1)

        return PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                PulseCardHeader(icon: "cpu", title: "模型分布", tint: PulseTheme.blue) {
                    Text("\(snapshot.models.count) 个活跃模型")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if snapshot.models.isEmpty {
                    Text("该时间段暂无模型调用记录")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 130)
                } else {
                    if !geminiModels.isEmpty {
                        Text("Gemini 系列")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        twoColumnBars(models: geminiModels, maxTok: maxTok, tint: PulseTheme.blue)
                    }

                    if !claudeModels.isEmpty {
                        Text("Claude 系列")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, geminiModels.isEmpty ? 0 : 4)
                        twoColumnBars(models: claudeModels, maxTok: maxTok, tint: PulseTheme.amber)
                    }
                }
            }
        }
    }

    private func twoColumnBars(models: [ModelTelemetrySummary], maxTok: UInt64, tint: Color) -> some View {
        let cols = [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)]
        return LazyVGrid(columns: cols, spacing: 9) {
            ForEach(models.prefix(8)) { item in
                let ratio = Double(item.totalTokens) / Double(maxTok)
                HStack(spacing: 8) {
                    Text(shortModelName(item.model))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: 96, alignment: .leading)

                    PulseThinBar(fraction: ratio, tint: tint, height: 5)

                    Text(AppFormatters.compactCount(item.totalTokens))
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
    }

    // MARK: - Activity Stats Card (Like Pulse's "活动")

    private var activityStatsCard: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                PulseCardHeader(icon: "waveform", title: "活动", tint: PulseTheme.slate)

                VStack(spacing: 10) {
                    PulseKeyValueRow(label: "总对话轮次", value: "\(snapshot.totalTurns)")
                    PulseKeyValueRow(label: "输入 Token", value: AppFormatters.compactCount(snapshot.totalInputTokens))
                    PulseKeyValueRow(label: "输出 Token", value: AppFormatters.compactCount(snapshot.totalOutputTokens))
                    PulseKeyValueRow(label: "缓存节省", value: AppFormatters.compactCount(snapshot.totalCacheTokens), valueColor: PulseTheme.green)
                    PulseKeyValueRow(label: "平均首字延迟", value: snapshot.avgTtftMs > 0 ? "\(snapshot.avgTtftMs) ms" : "—")
                    PulseKeyValueRow(label: "扫描会话文件", value: "\(snapshot.scannedFiles) 个")
                }
            }
        }
    }

    // MARK: - Top Models Ranked Card (Like Pulse's "CPU 占用最多")

    private var topModelsCard: some View {
        let cols = [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)]
        return PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                PulseCardHeader(icon: "flame.fill", title: "模型消耗排行", tint: PulseTheme.blue) {
                    Text("按总 Token 排序")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if snapshot.models.isEmpty {
                    Text("暂无模型统计记录")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 8)
                } else {
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(snapshot.models.prefix(8)) { item in
                            let isClaude = item.model.lowercased().contains("claude")
                            HStack(spacing: 8) {
                                SwiftUIPoolImage(pool: isClaude ? .claude : .gemini, size: 16)
                                Text(item.model)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text("\(item.turns) 轮")
                                    .font(.system(size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(.tertiary)
                                Spacer(minLength: 6)
                                Text(AppFormatters.compactCount(item.totalTokens))
                                    .font(.system(size: 12, weight: .bold))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func legendDot(_ title: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6.5, height: 6.5)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func shortModelName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "claude-", with: "")
            .replacingOccurrences(of: "gemini-", with: "g-")
    }

    private func reload() async {
        isLoading = true
        snapshot = await store.fetchTelemetry(range: selectedRange)
        isLoading = false
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "antigravity-telemetry-\(selectedRange.rawValue).json"
        if panel.runModal() == .OK, let url = panel.url {
            let payload: [String: Any] = [
                "range": selectedRange.rawValue,
                "total_tokens": snapshot.totalTokens,
                "input_tokens": snapshot.totalInputTokens,
                "output_tokens": snapshot.totalOutputTokens,
                "cache_tokens": snapshot.totalCacheTokens,
                "cache_hit_rate": snapshot.cacheHitRate,
                "avg_tps": snapshot.avgTps,
                "avg_ttft_ms": snapshot.avgTtftMs,
                "total_turns": snapshot.totalTurns,
                "scanned_files": snapshot.scannedFiles,
                "models": snapshot.models.map { [
                    "model": $0.model,
                    "total_tokens": $0.totalTokens,
                    "turns": $0.turns
                ] }
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: url)
                store.showToast("已导出遥测数据：\(url.lastPathComponent)")
            }
        }
    }
}
