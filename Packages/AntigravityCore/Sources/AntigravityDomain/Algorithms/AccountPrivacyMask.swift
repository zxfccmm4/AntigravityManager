import Foundation

/// Pure privacy-masking formatters for hiding account emails, display names,
/// and hardware fingerprint IDs during screen sharing or screenshots.
public enum AccountPrivacyMask: Sendable {
    public static func maskEmail(_ email: String, masked: Bool) -> String {
        guard masked else { return email }
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let parts = trimmed.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return maskLocalSegment(trimmed)
        }

        let maskedLocal = maskLocalSegment(String(parts[0]))
        let maskedDomain = maskDomainSegment(String(parts[1]))
        return "\(maskedLocal)@\(maskedDomain)"
    }

    /// Strips the `@gmail.com` suffix (case-insensitive) for compact menu bar / notch display,
    /// keeping non-Gmail domains intact, and applies privacy masking when enabled.
    public static func compactMenuBarEmail(_ email: String, masked: Bool) -> String {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let gmailSuffix = "@gmail.com"
        let compact: String
        if trimmed.lowercased().hasSuffix(gmailSuffix) {
            let local = String(trimmed.dropLast(gmailSuffix.count))
            compact = local.isEmpty ? trimmed : local
        } else {
            compact = trimmed
        }
        return maskEmail(compact, masked: masked)
    }

    public static func maskDisplayTitle(for account: Account, masked: Bool) -> String {
        guard masked else { return account.displayTitle }
        if let name = account.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return maskName(name)
        }
        let local = account.email.split(separator: "@", maxSplits: 1).first.map(String.init) ?? account.email
        return maskLocalSegment(local)
    }

    public static func maskName(_ name: String, masked: Bool = true) -> String {
        guard masked else { return name }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        switch trimmed.count {
        case 1:
            return "•"
        case 2:
            return "\(trimmed.prefix(1))•"
        default:
            return "\(trimmed.prefix(1))•••"
        }
    }

    public static func maskIdentifier(_ identifier: String, masked: Bool) -> String {
        guard masked else { return identifier }
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 8 else { return "••••••••" }
        return "\(trimmed.prefix(4))••••\(trimmed.suffix(4))"
    }

    private static func maskLocalSegment(_ local: String) -> String {
        switch local.count {
        case 0:
            return "•••"
        case 1:
            return "•"
        case 2:
            return "\(local.prefix(1))••"
        case 3, 4:
            return "\(local.prefix(1))•••\(local.suffix(1))"
        default:
            return "\(local.prefix(2))•••\(local.suffix(1))"
        }
    }

    private static func maskDomainSegment(_ domain: String) -> String {
        let segments = domain.split(separator: ".", omittingEmptySubsequences: true)
        guard segments.count >= 2, let first = segments.first, let tld = segments.last else {
            return "•••"
        }
        let maskedHost = first.count <= 1 ? "•" : "\(first.prefix(1))•••"
        return "\(maskedHost).\(tld)"
    }
}
