import AntigravityCore
import AppKit

// MARK: - Apple HIG Semantic Palette (Pure AppKit)

@MainActor
enum ApplePalette {
    static var geminiTint: NSColor { .systemBlue }
    static var claudeTint: NSColor { .systemOrange }
    static var healthy: NSColor { .systemGreen }
    static var warning: NSColor { .systemOrange }
    static var critical: NSColor { .systemRed }
    static var accent: NSColor { .controlAccentColor }

    static func statusColor(for level: QuotaHealthLevel) -> NSColor {
        switch level {
        case .healthy: return .systemGreen
        case .warning: return .systemOrange
        case .critical, .depleted: return .systemRed
        case .unknown: return .tertiaryLabelColor
        }
    }

    static func barColor(for percent: Double?, poolTint: NSColor) -> NSColor {
        guard let percent, percent.isFinite else { return .quaternaryLabelColor }
        if percent < 15 { return .systemRed }
        if percent < 30 { return .systemOrange }
        return poolTint
    }

    static func quotaTextColor(for percent: Double?) -> NSColor {
        guard let percent, percent.isFinite else { return .tertiaryLabelColor }
        if percent < 15 { return .systemRed }
        if percent < 30 { return .systemOrange }
        return .labelColor
    }

    static func tierColor(for tier: SubscriptionTier) -> NSColor {
        switch tier {
        case .ultra: return .systemPink
        case .pro: return .systemIndigo
        case .enterprise: return .systemTeal
        case .free: return .secondaryLabelColor
        }
    }

    static func hostStatusColor(running: Bool, installed: Bool) -> NSColor {
        if running { return .systemGreen }
        if installed { return .tertiaryLabelColor }
        return .quaternaryLabelColor
    }
}

// MARK: - Quota Health Level

enum QuotaHealthLevel: Equatable {
    case healthy
    case warning
    case critical
    case depleted
    case unknown

    init(percent: Double?) {
        guard let percent, percent.isFinite else {
            self = .unknown
            return
        }
        if percent <= 0.5 {
            self = .depleted
        } else if percent < 15 {
            self = .critical
        } else if percent < 35 {
            self = .warning
        } else {
            self = .healthy
        }
    }

    var badgeText: String {
        switch self {
        case .healthy: return "健康"
        case .warning: return "偏低"
        case .critical: return "紧张"
        case .depleted: return "耗尽"
        case .unknown: return "未知"
        }
    }

    var severityRank: Int {
        switch self {
        case .depleted: return 4
        case .critical: return 3
        case .warning: return 2
        case .healthy: return 1
        case .unknown: return 0
        }
    }

    static func worst(_ levels: [QuotaHealthLevel]) -> QuotaHealthLevel {
        levels.max(by: { $0.severityRank < $1.severityRank }) ?? .unknown
    }
}

// MARK: - Formatters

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
        return formatRelativePast(Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    static func relativeDate(date: Date?) -> String {
        guard let date else { return "从未" }
        return formatRelativePast(date)
    }

    private static func formatRelativePast(_ date: Date) -> String {
        let diff = Date().timeIntervalSince(date)
        if abs(diff) < 30 { return "刚刚" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - AppKit Icon Resolver

@MainActor
enum AppIconResolver {
    enum PoolKind {
        case gemini
        case claude

        var assetName: String {
            self == .gemini ? "PoolIconGemini" : "PoolIconClaude"
        }

        var fallbackSymbol: String {
            self == .gemini ? "sparkles" : "brain.head.profile"
        }

        @MainActor
        var tint: NSColor {
            self == .gemini ? ApplePalette.geminiTint : ApplePalette.claudeTint
        }
    }

    private static var hostCache: [TargetHost: NSImage] = [:]
    private static var assetCache: [String: NSImage] = [:]

    static func icon(for host: TargetHost, size: CGFloat = 18) -> NSImage? {
        if let cached = hostCache[host] {
            return resized(cached, to: size)
        }
        let resolved: NSImage?
        switch host {
        case .app:
            resolved = liveAppIcon(candidates: ["/Applications/Antigravity.app"]) ?? namedNormalized("HostIconApp")
        case .ide:
            resolved = liveAppIcon(candidates: ["/Applications/Antigravity IDE.app"]) ?? namedNormalized("HostIconIDE")
        case .plugin:
            resolved = liveAppIcon(candidates: ["/Applications/Cursor.app", "/Applications/Visual Studio Code.app"]) ?? namedNormalized("HostIconACP")
        case .agy:
            resolved = namedNormalized("HostIconCLI") ?? liveAppIcon(candidates: ["/System/Applications/Utilities/Terminal.app"])
        case .all:
            resolved = namedNormalized("HostIconApp")
        }
        if let resolved {
            hostCache[host] = resolved
            return resized(resolved, to: size)
        }
        return symbol(host.symbolName, pointSize: size * 0.72)
    }

    static func poolIcon(_ pool: PoolKind, size: CGFloat = 18) -> NSImage? {
        if let img = namedNormalized(pool.assetName) {
            return resized(img, to: size)
        }
        return symbol(pool.fallbackSymbol, pointSize: size * 0.78, tint: pool.tint)
    }

    static func brandIcon(size: CGFloat = 24) -> NSImage? {
        if let img = namedNormalized("BrandMark") ?? namedNormalized("HostIconApp") {
            return resized(img, to: size)
        }
        return symbol("sparkles", pointSize: size * 0.75, tint: .controlAccentColor)
    }

    static func symbol(
        _ name: String,
        pointSize: CGFloat = 13,
        weight: NSFont.Weight = .medium,
        tint: NSColor? = nil
    ) -> NSImage? {
        var cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        if let tint {
            cfg = cfg.applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
        }
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
        if tint == nil {
            img?.isTemplate = true
        }
        return img
    }

    static func namedNormalized(_ name: String) -> NSImage? {
        if let cached = assetCache[name] {
            return cached
        }
        guard let img = NSImage(named: name) else { return nil }
        let copy = (img.copy() as? NSImage) ?? img
        copy.size = NSSize(width: 32, height: 32)
        assetCache[name] = copy
        return copy
    }

    private static func resized(_ image: NSImage, to size: CGFloat) -> NSImage {
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = NSSize(width: size, height: size)
        return copy
    }

    private static func liveAppIcon(candidates: [String]) -> NSImage? {
        let fm = FileManager.default
        for path in candidates {
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            if fm.fileExists(atPath: resolved) {
                let icon = NSWorkspace.shared.icon(forFile: resolved)
                let copy = (icon.copy() as? NSImage) ?? icon
                copy.size = NSSize(width: 32, height: 32)
                return copy
            }
        }
        return nil
    }
}
