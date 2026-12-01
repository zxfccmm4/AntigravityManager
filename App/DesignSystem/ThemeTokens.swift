import AntigravityCore
import SwiftUI

enum AppleTokens {
    static let geminiTint: Color = .blue
    static let claudeTint: Color = Color(red: 0.85, green: 0.47, blue: 0.34)
    static let healthy: Color = .green
    static let warning: Color = .orange
    static let critical: Color = .red
    static let ultraTint: Color = .purple
    static let enterpriseTint: Color = .teal

    static var windowCanvas: Color { Color(nsColor: .windowBackgroundColor) }
    static var cardSurface: Color { Color(nsColor: .controlBackgroundColor) }
    static var nestedSurface: Color { Color.primary.opacity(0.045) }
    static var hairline: Color { Color.primary.opacity(0.09) }

    static func quotaColor(for percent: Double) -> Color {
        if percent >= 50 { return .green }
        if percent >= 20 { return .orange }
        return .red
    }

    static func tierColor(for tier: SubscriptionTier) -> Color {
        switch tier {
        case .ultra: return .purple
        case .pro: return .blue
        case .enterprise: return .teal
        case .free: return .secondary
        }
    }

    static func hostTint(running: Bool, installed: Bool) -> Color {
        if running { return .green }
        if installed { return .blue }
        return .secondary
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
}
