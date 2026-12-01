import AntigravityCore
import SwiftUI

/// Precision macOS 26 Design Tokens (90% neutral canvas + 1px hairlines + <10% restrained semantic & dual-pool accents).
enum AppleTokens {
    // MARK: - Dual-Pool Identity Colors

    /// Cobalt blue for Gemini quota tracks & telemetry peak highlights.
    static let geminiTint: Color = Color(red: 0.145, green: 0.388, blue: 0.922) // #2563EB
    /// Terracotta clay orange for Claude quota tracks.
    static let claudeTint: Color = Color(red: 0.851, green: 0.467, blue: 0.341) // #D97757

    // MARK: - Semantic Status Colors (Used strictly for dots, low-quota alerts, and errors)

    static let healthy: Color = Color(red: 0.133, green: 0.773, blue: 0.369)  // #22C55E
    static let warning: Color = Color(red: 0.918, green: 0.549, blue: 0.047)  // #EA8C0C
    static let critical: Color = Color(red: 0.863, green: 0.149, blue: 0.149) // #DC2626

    // MARK: - Neutral Surface Ladder (Light / Dark)

    static func canvasBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.067, green: 0.071, blue: 0.078) // #111214
            : Color(red: 0.969, green: 0.973, blue: 0.980) // #F7F8FA
    }

    static func surfaceBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.094, green: 0.098, blue: 0.114) // #18191D
            : Color.white
    }

    static func elevatedSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.125, green: 0.133, blue: 0.153) // #202227
            : Color(red: 0.945, green: 0.949, blue: 0.957) // #F1F2F4
    }

    static func hoverSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.045)
            : Color.black.opacity(0.032)
    }

    static func selectedSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.085)
            : Color.black.opacity(0.055)
    }

    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.09)
            : Color.black.opacity(0.085)
    }

    static func subtleHairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.055)
            : Color.black.opacity(0.055)
    }

    // MARK: - Matte High-Contrast Primary Control

    static func primaryActionFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.945, green: 0.953, blue: 0.965) // #F1F3F6
            : Color(red: 0.067, green: 0.094, blue: 0.153) // #111827
    }

    static func primaryActionText(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.067, green: 0.071, blue: 0.078)
            : Color.white
    }

    // MARK: - Pool & Quota Color Helpers

    /// Healthy bars keep their crisp domain color (Gemini cobalt / Claude terracotta);
    /// only drop to amber (<30%) or red (<15%) when attention is actually needed.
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

    static func quotaColor(for percent: Double) -> Color {
        if percent >= 40 { return healthy }
        if percent >= 15 { return warning }
        return critical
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

    static func countdown(fromISO isoString: String?) -> String? {
        guard let isoString, !isoString.isEmpty else { return nil }
        guard let target = isoFrac.date(from: isoString) ?? isoPlain.date(from: isoString) else {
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
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    static func relativeDate(date: Date?) -> String {
        guard let date else { return "尚未同步" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}
