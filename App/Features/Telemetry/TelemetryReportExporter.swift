import AntigravityCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum TelemetryPosterTheme: String, CaseIterable, Identifiable {
    case obsidian = "深邃黑曜"
    case midnight = "午夜深蓝"
    case graphite = "石墨磨砂"
    case daylight = "浅色纯净"

    var id: String { rawValue }

    var backgroundGradient: [Color] {
        switch self {
        case .obsidian: return [Color(red: 0.08, green: 0.08, blue: 0.10), Color(red: 0.04, green: 0.04, blue: 0.06)]
        case .midnight: return [Color(red: 0.07, green: 0.11, blue: 0.20), Color(red: 0.04, green: 0.06, blue: 0.12)]
        case .graphite: return [Color(red: 0.14, green: 0.15, blue: 0.17), Color(red: 0.09, green: 0.10, blue: 0.12)]
        case .daylight: return [Color(red: 0.96, green: 0.97, blue: 0.99), Color(red: 0.92, green: 0.94, blue: 0.97)]
        }
    }

    var cardFill: Color {
        self == .daylight ? .white.opacity(0.92) : .white.opacity(0.08)
    }

    var primaryText: Color {
        self == .daylight ? Color(white: 0.10) : .white
    }

    var secondaryText: Color {
        self == .daylight ? Color(white: 0.42) : Color.white.opacity(0.66)
    }
}

@MainActor
enum TelemetryReportExporter {
    static func renderPNGImage(snapshot: TelemetrySnapshot, theme: TelemetryPosterTheme) -> NSImage? {
        let poster = TelemetryPosterCanvas(snapshot: snapshot, theme: theme)
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 1.0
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
        panel.title = "导出 1280×720 本地遥测海报"
        if panel.runModal() == .OK, let url = panel.url {
            try? pngData.write(to: url, options: .atomic)
        }
        return true
    }
}

private struct TelemetryPosterCanvas: View {
    let snapshot: TelemetrySnapshot
    let theme: TelemetryPosterTheme

    private var maxHourTokens: UInt64 {
        max(1, snapshot.hourlyBuckets.map(\.totalTokens).max() ?? 1)
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: theme.backgroundGradient,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 14) {
                    BrandMarkIcon(size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Antigravity Manager · \(snapshot.range.displayName)本地遥测")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text("Zero-Proxy Local Telemetry · Native macOS 26 SwiftUI")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer()
                }

                HStack(spacing: 20) {
                    posterKPI(title: "总 Token", value: AppFormatters.compactCount(snapshot.totalTokens), tint: .blue)
                    posterKPI(title: "缓存命中率", value: String(format: "%.1f%%", snapshot.cacheHitRate), tint: .green)
                    posterKPI(title: "平均速率", value: String(format: "%.1f tok/s", snapshot.avgTps), tint: .orange)
                    posterKPI(title: "统计轮次", value: "\(snapshot.totalTurns)", tint: .purple)
                }

                VStack(alignment: .leading, spacing: 18) {
                    Text("24 小时用量分布")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(theme.primaryText)

                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(snapshot.hourlyBuckets) { b in
                            let totalH = max(6, 232 * CGFloat(b.totalTokens) / CGFloat(maxHourTokens))
                            let cacheH = b.cacheTokens > 0 ? min(totalH, max(4, 232 * CGFloat(b.cacheTokens) / CGFloat(maxHourTokens))) : 0

                            VStack(spacing: 6) {
                                ZStack(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(theme.primaryText.opacity(0.08))
                                        .frame(height: 232)
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.blue.gradient)
                                        .frame(height: totalH)
                                    if cacheH > 0 {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color.green.gradient)
                                            .frame(height: cacheH)
                                    }
                                }
                                Text(b.hour % 6 == 0 ? String(format: "%02d", b.hour) : " ")
                                    .font(.system(size: 11, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(24)
                .background(theme.cardFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(theme.primaryText.opacity(0.08), lineWidth: 1)
                )
            }
            .padding(52)
        }
        .frame(width: 1280, height: 720)
    }

    private func posterKPI(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.cardFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.primaryText.opacity(0.08), lineWidth: 1)
        )
    }
}
