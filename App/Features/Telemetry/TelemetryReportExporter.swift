import AntigravityCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum TelemetryPosterTheme: String, CaseIterable, Identifiable {
    case daylight = "浅色精密"
    case obsidian = "深邃黑曜"
    case graphite = "石墨灰岩"
    case midnight = "午夜石板"

    var id: String { rawValue }

    var isLight: Bool { self == .daylight }

    var canvasBackground: Color {
        switch self {
        case .daylight: return Color(red: 0.969, green: 0.973, blue: 0.980) // #F7F8FA
        case .obsidian: return Color(red: 0.067, green: 0.071, blue: 0.078) // #111214
        case .graphite: return Color(red: 0.102, green: 0.108, blue: 0.122) // #1A1B1F
        case .midnight: return Color(red: 0.055, green: 0.071, blue: 0.106) // #0E121B
        }
    }

    var surfaceFill: Color {
        switch self {
        case .daylight: return Color.white
        case .obsidian: return Color(red: 0.094, green: 0.098, blue: 0.114) // #18191D
        case .graphite: return Color(red: 0.133, green: 0.141, blue: 0.161) // #222429
        case .midnight: return Color(red: 0.082, green: 0.106, blue: 0.157) // #151B28
        }
    }

    var chipFill: Color {
        isLight ? Color(red: 0.945, green: 0.949, blue: 0.957) : Color.white.opacity(0.06)
    }

    var hairline: Color {
        isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.10)
    }

    var primaryText: Color {
        isLight ? Color(red: 0.067, green: 0.094, blue: 0.153) : Color(red: 0.953, green: 0.961, blue: 0.973)
    }

    var secondaryText: Color {
        isLight ? Color(red: 0.38, green: 0.41, blue: 0.46) : Color.white.opacity(0.60)
    }

    var tertiaryText: Color {
        isLight ? Color(red: 0.56, green: 0.59, blue: 0.64) : Color.white.opacity(0.36)
    }

    var neutralBarFill: Color {
        isLight ? Color.black.opacity(0.14) : Color.white.opacity(0.16)
    }

    var emptyBarTrack: Color {
        isLight ? Color.black.opacity(0.04) : Color.white.opacity(0.045)
    }
}

@MainActor
enum TelemetryReportExporter {
    static func renderPNGImage(snapshot: TelemetrySnapshot, theme: TelemetryPosterTheme) -> NSImage? {
        let poster = TelemetryPosterCanvas(snapshot: snapshot, theme: theme)
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 2.0
        return renderer.nsImage
    }

    static func copyAndSavePoster(snapshot: TelemetrySnapshot, theme: TelemetryPosterTheme) -> Bool {
        guard let nsImage = renderPNGImage(snapshot: snapshot, theme: theme),
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            return false
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([nsImage])

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "antigravity-telemetry-\(snapshot.range.rawValue).png"
        panel.title = "导出 1280×720@2x 本地遥测海报"
        if panel.runModal() == .OK, let url = panel.url {
            try? pngData.write(to: url, options: .atomic)
        }
        return true
    }
}

/// Editorial Precision 1280×720 Poster (2x Retina output) matching the redesigned macOS 26 Hairline Cockpit.
private struct TelemetryPosterCanvas: View {
    let snapshot: TelemetrySnapshot
    let theme: TelemetryPosterTheme

    private var maxHourTokens: UInt64 {
        max(1, snapshot.hourlyBuckets.map(\.totalTokens).max() ?? 1)
    }

    private var peakBucket: HourlyTelemetryBucket? {
        guard let peak = snapshot.hourlyBuckets.max(by: { $0.totalTokens < $1.totalTokens }),
              peak.totalTokens > 0 else {
            return nil
        }
        return peak
    }

    private var generatedDateLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: Date())
    }

    var body: some View {
        ZStack {
            theme.canvasBackground

            // Crisp Editorial Inner Frame
            VStack(spacing: 0) {
                headerBand
                posterDivider
                kpiBand
                posterDivider
                mainSplitStage
                posterDivider
                footerBand
            }
            .background(theme.surfaceFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 1)
            )
            .padding(34)
        }
        .frame(width: 1280, height: 720)
    }

    // MARK: - 1. Header Band

    private var headerBand: some View {
        HStack(spacing: 14) {
            BrandMarkIcon(size: 32)

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Antigravity Manager")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.primaryText)

                Text(snapshot.range.displayName + "遥测")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(theme.chipFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(theme.hairline, lineWidth: 0.75)
                    )
            }

            Spacer()

            HStack(spacing: 8) {
                Circle()
                    .fill(AppleTokens.healthy)
                    .frame(width: 7, height: 7)
                Text("ZERO-PROXY LOCAL TELEMETRY")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(theme.secondaryText)
                Text("·")
                    .foregroundStyle(theme.tertiaryText)
                Text(generatedDateLabel)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
            }
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 22)
    }

    // MARK: - 2. Frameless 4-Column Hairline KPI Band

    private var kpiBand: some View {
        HStack(spacing: 0) {
            kpiCell(
                label: "总消耗 Token",
                value: AppFormatters.compactCount(snapshot.totalTokens),
                footnote: "输入 \(AppFormatters.compactCount(snapshot.totalInputTokens)) · 输出 \(AppFormatters.compactCount(snapshot.totalOutputTokens))"
            )

            verticalPosterDivider

            kpiCell(
                label: "缓存命中率",
                value: String(format: "%.1f%%", snapshot.cacheHitRate),
                footnote: "复用 \(AppFormatters.compactCount(snapshot.totalCacheTokens))"
            )

            verticalPosterDivider

            kpiCell(
                label: "平均生成速率",
                value: String(format: "%.1f tok/s", snapshot.avgTps),
                footnote: "平均首字延迟 \(snapshot.avgTtftMs) ms"
            )

            verticalPosterDivider

            kpiCell(
                label: "会话轮次",
                value: "\(snapshot.totalTurns)",
                footnote: "扫描 \(snapshot.scannedFiles) 份本地日志"
            )
        }
        .frame(height: 122)
    }

    private func kpiCell(label: String, value: String, footnote: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(theme.secondaryText)

            Text(value)
                .font(.system(size: 34, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(footnote)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - 3. Asymmetric Split Stage (Left 63% 24h Peak Bar Chart | Right 37% Top Models)

    private var mainSplitStage: some View {
        HStack(spacing: 0) {
            hourlyChartPanel
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            verticalPosterDivider

            topModelsPanel
                .frame(width: 440)
                .frame(maxHeight: .infinity)
        }
    }

    private var hourlyChartPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("24 小时用量节奏")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.primaryText)

                Spacer()

                if let peak = peakBucket {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(AppleTokens.geminiTint)
                            .frame(width: 8, height: 8)
                        Text(String(format: "峰值 %02d:00 · %@", peak.hour, AppFormatters.compactCount(peak.totalTokens)))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.primaryText)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(theme.chipFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(theme.hairline, lineWidth: 0.75)
                    )
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                ForEach(snapshot.hourlyBuckets) { b in
                    let isPeak = peakBucket?.hour == b.hour
                    let barH: CGFloat = b.totalTokens > 0
                        ? max(8, 250 * CGFloat(b.totalTokens) / CGFloat(maxHourTokens))
                        : 4

                    VStack(spacing: 8) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(theme.emptyBarTrack)
                                .frame(height: 250)

                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isPeak ? AppleTokens.geminiTint : (b.totalTokens > 0 ? theme.neutralBarFill : theme.emptyBarTrack))
                                .frame(height: barH)
                        }

                        Text(b.hour % 3 == 0 ? String(format: "%02d", b.hour) : " ")
                            .font(.system(size: 11, weight: isPeak ? .semibold : .medium, design: .monospaced))
                            .foregroundStyle(isPeak ? theme.primaryText : theme.tertiaryText)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 26)
    }

    private var topModelsPanel: some View {
        let topModels = Array(snapshot.models.prefix(5))
        let maxModelTokens = max(1, topModels.first?.totalTokens ?? 1)

        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("主力模型分布")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Text("TOP \(topModels.count)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
            }

            if topModels.isEmpty {
                Spacer()
                Text("当前时段暂无模型调用记录")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.tertiaryText)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                VStack(spacing: 16) {
                    ForEach(topModels) { m in
                        let ratio = Double(m.totalTokens) / Double(maxModelTokens)
                        let isClaude = m.model.lowercased().contains("claude")
                        let tint = isClaude ? AppleTokens.claudeTint : AppleTokens.geminiTint

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(m.model)
                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 6)
                                Text(AppFormatters.compactCount(m.totalTokens))
                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.primaryText)
                            }

                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(theme.emptyBarTrack)
                                    .frame(height: 5)
                                Capsule()
                                    .fill(tint)
                                    .frame(width: max(8, 376 * CGFloat(ratio)), height: 5)
                            }

                            HStack(spacing: 10) {
                                Text(String(format: "缓存 %.1f%%", m.cacheHitRate))
                                Text("·")
                                Text(String(format: "%.1f tok/s", m.avgTps))
                                Text("·")
                                Text("\(m.turns) 轮")
                            }
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.tertiaryText)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 26)
    }

    // MARK: - 4. Footer Band

    private var footerBand: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(TargetHost.individualHosts) { host in
                    HostAppIconView(host: host, size: 18, showShadow: false)
                }
            }

            Text("App · IDE · ACP · CLI 四宿主本地零代理遥测")
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryText)

            Spacer()

            Text("NATIVE MACOS 26 · SWIFT 6")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(theme.tertiaryText)
        }
        .padding(.horizontal, 34)
        .frame(height: 50)
    }

    // MARK: - Hairlines

    private var posterDivider: some View {
        Rectangle()
            .fill(theme.hairline)
            .frame(height: 1)
    }

    private var verticalPosterDivider: some View {
        Rectangle()
            .fill(theme.hairline)
            .frame(width: 1)
    }
}
