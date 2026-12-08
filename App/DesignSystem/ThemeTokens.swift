import AntigravityCore
import AppKit
import SwiftUI

/// Native macOS 26 Apple HIG Design Tokens.
/// Grounded in AppKit/SwiftUI system semantic colors (`windowBackgroundColor`, `controlBackgroundColor`,
/// `separatorColor`, `Color.accentColor`) so the entire app harmonizes seamlessly with macOS 26 Light/Dark,
/// accent color, and Increased Contrast accessibility settings.
enum AppleTokens {
    // MARK: - Dual-Pool Identity Colors

    /// Apple system blue for Gemini quota tracks & telemetry highlights.
    static let geminiTint: Color = .blue
    /// Warm terracotta clay for Claude quota tracks.
    static let claudeTint: Color = Color(red: 0.851, green: 0.467, blue: 0.341)

    // MARK: - Apple Semantic Status Colors

    static let healthy: Color = .green
    static let warning: Color = .orange
    static let critical: Color = .red

    // MARK: - Native macOS Semantic Surfaces

    static var canvasBackground: Color { Color(nsColor: .windowBackgroundColor) }
    static var surfaceBackground: Color { Color(nsColor: .controlBackgroundColor) }
    static var elevatedSurface: Color { Color(nsColor: .quaternarySystemFill) }
    static var hoverSurface: Color { Color.primary.opacity(0.045) }
    static var selectedSurface: Color { Color.accentColor.opacity(0.11) }
    static var hairline: Color { Color(nsColor: .separatorColor) }
    static var subtleHairline: Color { Color(nsColor: .separatorColor).opacity(0.55) }

    // MARK: - Pool & Quota Color Helpers

    /// Healthy bars retain their calm domain identity (Gemini blue / Claude terracotta);
    /// only shift to system orange (<30%) or system red (<15%) when action is needed.
    static func poolBarColor(percent: Double?, poolTint: Color) -> Color {
        guard let percent else { return Color.primary.opacity(0.18) }
        if percent < 15 { return critical }
        if percent < 30 { return warning }
        return poolTint
    }

    static func quotaTextColor(for percent: Double?) -> Color {
        guard let percent else { return .secondary }
        if percent < 15 { return critical }
        if percent < 30 { return warning }
        return .primary
    }

    static func hostTint(running: Bool, installed: Bool) -> Color {
        if running { return healthy }
        if installed { return Color.secondary.opacity(0.55) }
        return Color.secondary.opacity(0.28)
    }
}

@MainActor
enum AppFormatters {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f
    }()

    static func compactCount(_ value: UInt64) -> String {
        let d = Double(value)
        if d >= 1_000_000_000 { return String(format: "%.2fB", d / 1_000_000_000) }
        if d >= 1_000_000 { return String(format: "%.2fM", d / 1_000_000) }
        if d >= 1_000 { return String(format: "%.1fK", d / 1_000) }
        return "\(value)"
    }

    static func formatBytes(_ bytes: UInt64) -> String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        return fmt.string(fromByteCount: Int64(bytes))
    }

    static func quotaPercent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let clamped = min(max(value, 0), 100)
        if clamped <= 0.001 { return "0%" }
        if clamped < 10.0, abs(clamped - clamped.rounded()) >= 0.05 {
            return String(format: "%.1f%%", clamped)
        }
        return "\(Int(clamped.rounded()))%"
    }

    static func parseISO(_ isoString: String?) -> Date? {
        guard let isoString, !isoString.isEmpty else { return nil }
        return isoFrac.date(from: isoString) ?? isoPlain.date(from: isoString)
    }

    static func countdown(fromISO isoString: String?, remainingPercent: Double? = nil) -> String? {
        if let remainingPercent, remainingPercent >= 99.95 {
            return "满额"
        }
        guard let target = parseISO(isoString) else {
            return nil
        }
        let secs = Int(target.timeIntervalSinceNow)
        if secs <= 0 { return "即将重置" }
        let days = secs / 86400
        let hours = (secs % 86400) / 3600
        let mins = (secs % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(max(1, mins))m"
    }

    static func relativeDate(timestamp: Int64) -> String {
        guard timestamp > 0 else { return "从未" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        return formatRelativePast(date)
    }

    static func relativeDate(date: Date?) -> String {
        guard let date else { return "尚未同步" }
        return formatRelativePast(date)
    }

    private static func formatRelativePast(_ date: Date) -> String {
        let now = Date()
        let elapsed = now.timeIntervalSince(date)
        if elapsed < 5 {
            return "刚刚"
        }
        return relativeFormatter.localizedString(for: date, relativeTo: now)
    }
}
