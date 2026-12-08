import Foundation

// MARK: - Target Host

public enum TargetHost: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case app
    case ide
    case plugin
    case agy
    case all

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .app: return "App"
        case .ide: return "IDE"
        case .plugin: return "ACP"
        case .agy: return "CLI"
        case .all: return "全部"
        }
    }

    public var fullTitle: String {
        switch self {
        case .app: return "Antigravity App"
        case .ide: return "Antigravity IDE"
        case .plugin: return "VS Code / Cursor ACP"
        case .agy: return "Antigravity CLI (agy)"
        case .all: return "全部 4 宿主"
        }
    }

    public var symbolName: String {
        switch self {
        case .app: return "macwindow"
        case .ide: return "chevron.left.forwardslash.chevron.right"
        case .plugin: return "puzzlepiece.extension"
        case .agy: return "terminal"
        case .all: return "square.grid.2x2"
        }
    }

    public static var individualHosts: [TargetHost] {
        [.app, .ide, .plugin, .agy]
    }
}

// MARK: - Token Info

public struct TokenInfo: Codable, Equatable, Hashable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresIn: Int64
    public var tokenType: String
    public var expiryTimestamp: Int64
    public var projectId: String?
    public var idToken: String?
    public var oauthClientKey: String?
    public var isGcpTos: Bool

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case tokenType = "token_type"
        case expiryTimestamp = "expiry_timestamp"
        case projectId = "project_id"
        case idToken = "id_token"
        case oauthClientKey = "oauth_client_key"
        case isGcpTos = "is_gcp_tos"
    }

    public init(
        accessToken: String,
        refreshToken: String,
        expiresIn: Int64 = 3600,
        tokenType: String = "Bearer",
        expiryTimestamp: Int64 = Int64(Date().timeIntervalSince1970) + 3600,
        projectId: String? = nil,
        idToken: String? = nil,
        oauthClientKey: String? = "antigravity",
        isGcpTos: Bool = false
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresIn = expiresIn
        self.tokenType = tokenType
        self.expiryTimestamp = expiryTimestamp
        self.projectId = projectId
        self.idToken = idToken
        self.oauthClientKey = oauthClientKey
        self.isGcpTos = isGcpTos
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken) ?? ""
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken) ?? ""
        expiresIn = try c.decodeIfPresent(Int64.self, forKey: .expiresIn) ?? 3600
        tokenType = try c.decodeIfPresent(String.self, forKey: .tokenType) ?? "Bearer"
        expiryTimestamp = try c.decodeIfPresent(Int64.self, forKey: .expiryTimestamp) ?? 0
        projectId = try c.decodeIfPresent(String.self, forKey: .projectId)
        idToken = try c.decodeIfPresent(String.self, forKey: .idToken)
        oauthClientKey = try c.decodeIfPresent(String.self, forKey: .oauthClientKey)
        isGcpTos = try c.decodeIfPresent(Bool.self, forKey: .isGcpTos) ?? false
    }

    public var isExpiredOrExpiringSoon: Bool {
        let now = Int64(Date().timeIntervalSince1970)
        let expirySeconds = expiryTimestamp > 10_000_000_000 ? expiryTimestamp / 1000 : expiryTimestamp
        return accessToken.isEmpty || expirySeconds <= now + 300
    }
}

// MARK: - Device Profile

public struct DeviceProfile: Codable, Equatable, Hashable, Sendable {
    public var machineId: String
    public var macMachineId: String
    public var devDeviceId: String
    public var sqmId: String

    enum CodingKeys: String, CodingKey {
        case machineId = "machine_id"
        case macMachineId = "mac_machine_id"
        case devDeviceId = "dev_device_id"
        case sqmId = "sqm_id"
    }

    public init(machineId: String, macMachineId: String, devDeviceId: String, sqmId: String) {
        self.machineId = machineId
        self.macMachineId = macMachineId
        self.devDeviceId = devDeviceId
        self.sqmId = sqmId
    }
}

public struct DeviceProfileSnapshot: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var label: String
    public var createdAt: Int64
    public var profile: DeviceProfile

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case createdAt = "created_at"
        case profile
    }

    public init(
        id: String = UUID().uuidString,
        label: String,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970),
        profile: DeviceProfile
    ) {
        self.id = id
        self.label = label
        self.createdAt = createdAt
        self.profile = profile
    }
}

// MARK: - Quota Models

public struct QuotaBucket: Codable, Equatable, Hashable, Sendable {
    public var bucketId: String
    public var window: String
    public var remainingFraction: Double
    public var resetTime: String
    public var observedAt: Int64?
    public var displayName: String?
    public var description: String?

    enum CodingKeys: String, CodingKey {
        case bucketId = "bucket_id"
        case bucketIdCamel = "bucketId"
        case window
        case remainingFraction = "remaining_fraction"
        case remainingFractionCamel = "remainingFraction"
        case resetTime = "reset_time"
        case resetTimeCamel = "resetTime"
        case observedAt = "observed_at"
        case observedAtCamel = "observedAt"
        case displayName = "display_name"
        case displayNameCamel = "displayName"
        case description
    }

    public init(
        bucketId: String = "",
        window: String = "",
        remainingFraction: Double = 0,
        resetTime: String = "",
        observedAt: Int64? = nil,
        displayName: String? = nil,
        description: String? = nil
    ) {
        self.bucketId = bucketId
        self.window = window
        self.remainingFraction = remainingFraction
        self.resetTime = resetTime
        self.observedAt = observedAt
        self.displayName = displayName
        self.description = description
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bucketId = try c.decodeIfPresent(String.self, forKey: .bucketId)
            ?? c.decodeIfPresent(String.self, forKey: .bucketIdCamel)
            ?? ""
        window = try c.decodeIfPresent(String.self, forKey: .window) ?? ""
        remainingFraction = try c.decodeIfPresent(Double.self, forKey: .remainingFraction)
            ?? c.decodeIfPresent(Double.self, forKey: .remainingFractionCamel)
            ?? 0
        resetTime = try c.decodeIfPresent(String.self, forKey: .resetTime)
            ?? c.decodeIfPresent(String.self, forKey: .resetTimeCamel)
            ?? ""
        observedAt = try c.decodeIfPresent(Int64.self, forKey: .observedAt)
            ?? c.decodeIfPresent(Int64.self, forKey: .observedAtCamel)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
            ?? c.decodeIfPresent(String.self, forKey: .displayNameCamel)
        description = try c.decodeIfPresent(String.self, forKey: .description)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(bucketId, forKey: .bucketId)
        try c.encode(window, forKey: .window)
        try c.encode(remainingFraction, forKey: .remainingFraction)
        try c.encode(resetTime, forKey: .resetTime)
        try c.encodeIfPresent(observedAt, forKey: .observedAt)
        try c.encodeIfPresent(displayName, forKey: .displayName)
        try c.encodeIfPresent(description, forKey: .description)
    }

    public var percentage: Double {
        min(max(remainingFraction * 100.0, 0.0), 100.0)
    }

    public var isFiveHourWindow: Bool {
        let w = window.lowercased()
        let b = bucketId.lowercased()
        let d = (displayName ?? "").lowercased()
        return w == "5h"
            || w == "five_hour"
            || w == "5_hour"
            || w.contains("5h")
            || b.hasSuffix("-5h")
            || b.contains("five_hour")
            || d.contains("five hour")
            || d.contains("5-hour")
    }

    public var isWeeklyWindow: Bool {
        let w = window.lowercased()
        let b = bucketId.lowercased()
        let d = (displayName ?? "").lowercased()
        return w == "weekly"
            || w == "7d"
            || w == "seven_day"
            || w.contains("week")
            || b.hasSuffix("-weekly")
            || b.hasSuffix("-7d")
            || d.contains("weekly")
    }
}

public struct QuotaGroup: Codable, Equatable, Hashable, Sendable {
    public var displayName: String
    public var description: String?
    public var buckets: [QuotaBucket]

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case displayNameCamel = "displayName"
        case description
        case buckets
    }

    public init(displayName: String = "", description: String? = nil, buckets: [QuotaBucket] = []) {
        self.displayName = displayName
        self.description = description
        self.buckets = buckets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
            ?? c.decodeIfPresent(String.self, forKey: .displayNameCamel)
            ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description)
        buckets = try c.decodeIfPresent([QuotaBucket].self, forKey: .buckets) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(displayName, forKey: .displayName)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encode(buckets, forKey: .buckets)
    }
}

public struct ModelQuota: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { name }
    public var name: String
    public var percentage: Double
    public var resetTime: String?
    public var displayName: String?

    enum CodingKeys: String, CodingKey {
        case name
        case percentage
        case resetTime = "reset_time"
        case resetTimeCamel = "resetTime"
        case displayName = "display_name"
        case displayNameCamel = "displayName"
    }

    public init(name: String, percentage: Double, resetTime: String? = nil, displayName: String? = nil) {
        self.name = name
        self.percentage = percentage
        self.resetTime = resetTime
        self.displayName = displayName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        percentage = try c.decodeIfPresent(Double.self, forKey: .percentage) ?? 0
        resetTime = try c.decodeIfPresent(String.self, forKey: .resetTime)
            ?? c.decodeIfPresent(String.self, forKey: .resetTimeCamel)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
            ?? c.decodeIfPresent(String.self, forKey: .displayNameCamel)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(percentage, forKey: .percentage)
        try c.encodeIfPresent(resetTime, forKey: .resetTime)
        try c.encodeIfPresent(displayName, forKey: .displayName)
    }
}

public struct DualPoolWindowSnapshot: Equatable, Hashable, Sendable {
    public let fiveHourPercent: Double?
    public let fiveHourResetTime: String?
    public let weeklyPercent: Double?
    public let weeklyResetTime: String?

    public init(
        fiveHourPercent: Double? = nil,
        fiveHourResetTime: String? = nil,
        weeklyPercent: Double? = nil,
        weeklyResetTime: String? = nil
    ) {
        self.fiveHourPercent = fiveHourPercent
        self.fiveHourResetTime = fiveHourResetTime
        self.weeklyPercent = weeklyPercent
        self.weeklyResetTime = weeklyResetTime
    }

    public var effectivePercent: Double? {
        switch (fiveHourPercent, weeklyPercent) {
        case let (a?, b?): return min(a, b)
        case let (a?, nil): return a
        case let (nil, b?): return b
        case (nil, nil): return nil
        }
    }

    public func percent(for window: QuotaDisplayWindow) -> Double? {
        switch window {
        case .fiveHour:
            return fiveHourPercent ?? weeklyPercent
        case .weekly:
            return weeklyPercent ?? fiveHourPercent
        case .bottleneck:
            return effectivePercent
        }
    }

    public func resetTime(for window: QuotaDisplayWindow) -> String? {
        switch window {
        case .fiveHour:
            return fiveHourPercent != nil ? fiveHourResetTime : weeklyResetTime
        case .weekly:
            return weeklyPercent != nil ? weeklyResetTime : fiveHourResetTime
        case .bottleneck:
            switch (fiveHourPercent, weeklyPercent) {
            case let (a?, b?): return a <= b ? fiveHourResetTime : weeklyResetTime
            case (_?, nil): return fiveHourResetTime
            case (nil, _?): return weeklyResetTime
            case (nil, nil): return nil
            }
        }
    }
}

public struct QuotaSummary: Codable, Equatable, Hashable, Sendable {
    public var geminiPercentage: Double?
    public var claudePercentage: Double?
    public var subscriptionTier: String?
    public var rawTier: String?
    public var isForbidden: Bool
    public var forbiddenReason: String?
    public var quotaGroups: [QuotaGroup]?
    public var models: [ModelQuota]
    public var lastUpdated: Int64

    enum CodingKeys: String, CodingKey {
        case geminiPercentage = "gemini_percentage"
        case claudePercentage = "claude_percentage"
        case subscriptionTier = "subscription_tier"
        case rawTier = "raw_tier"
        case isForbidden = "is_forbidden"
        case forbiddenReason = "forbidden_reason"
        case quotaGroups = "quota_groups"
        case models
        case lastUpdated = "last_updated"
    }

    public init(
        geminiPercentage: Double? = nil,
        claudePercentage: Double? = nil,
        subscriptionTier: String? = nil,
        rawTier: String? = nil,
        isForbidden: Bool = false,
        forbiddenReason: String? = nil,
        quotaGroups: [QuotaGroup]? = nil,
        models: [ModelQuota] = [],
        lastUpdated: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.geminiPercentage = geminiPercentage
        self.claudePercentage = claudePercentage
        self.subscriptionTier = subscriptionTier
        self.rawTier = rawTier
        self.isForbidden = isForbidden
        self.forbiddenReason = forbiddenReason
        self.quotaGroups = quotaGroups
        self.models = models
        self.lastUpdated = lastUpdated
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        geminiPercentage = try c.decodeIfPresent(Double.self, forKey: .geminiPercentage)
        claudePercentage = try c.decodeIfPresent(Double.self, forKey: .claudePercentage)
        subscriptionTier = try c.decodeIfPresent(String.self, forKey: .subscriptionTier)
        rawTier = try c.decodeIfPresent(String.self, forKey: .rawTier)
        isForbidden = try c.decodeIfPresent(Bool.self, forKey: .isForbidden) ?? false
        forbiddenReason = try c.decodeIfPresent(String.self, forKey: .forbiddenReason)
        quotaGroups = try c.decodeIfPresent([QuotaGroup].self, forKey: .quotaGroups)
        models = try c.decodeIfPresent([ModelQuota].self, forKey: .models) ?? []
        lastUpdated = try c.decodeIfPresent(Int64.self, forKey: .lastUpdated) ?? 0
    }

    public func dualPoolSnapshot(for pool: ModelPoolPreference) -> DualPoolWindowSnapshot {
        if let groups = quotaGroups {
            for group in groups {
                let name = group.displayName.lowercased()
                let desc = (group.description ?? "").lowercased()
                let bucketIds = group.buckets.map { $0.bucketId.lowercased() }
                let isClaude = name.contains("claude") || desc.contains("claude")
                    || name.contains("3p") || desc.contains("3p")
                    || bucketIds.contains(where: { $0.contains("claude") || $0.contains("3p") })
                let isGemini = (name.contains("gemini") || desc.contains("gemini")
                    || bucketIds.contains(where: { $0.contains("gemini") }))
                    && !name.contains("argon")

                let matches: Bool = {
                    switch pool {
                    case .claude: return isClaude
                    case .gemini: return isGemini
                    case .balanced: return isClaude || isGemini
                    }
                }()
                if matches {
                    let b5 = group.buckets.first(where: { $0.isFiveHourWindow })
                    let bw = group.buckets.first(where: { $0.isWeeklyWindow })
                    if b5 != nil || bw != nil {
                        return DualPoolWindowSnapshot(
                            fiveHourPercent: b5?.percentage,
                            fiveHourResetTime: b5?.resetTime.isEmpty == false ? b5?.resetTime : nil,
                            weeklyPercent: bw?.percentage,
                            weeklyResetTime: bw?.resetTime.isEmpty == false ? bw?.resetTime : nil
                        )
                    }
                }
            }
        }

        let fallbackPct = pool == .claude ? effectiveClaudePercentage : effectiveGeminiPercentage
        let fallbackReset = models
            .filter { m in
                let l = m.name.lowercased()
                guard !l.hasPrefix("tab_") else { return false }
                let matches = pool == .claude ? (l.contains("claude") || l.contains("gpt")) : l.contains("gemini")
                return matches && !(m.resetTime ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            }
            .min(by: { $0.percentage < $1.percentage })?
            .resetTime
        return DualPoolWindowSnapshot(
            fiveHourPercent: fallbackPct,
            fiveHourResetTime: fallbackReset,
            weeklyPercent: nil,
            weeklyResetTime: nil
        )
    }

    public func geminiPercentage(for window: QuotaDisplayWindow) -> Double? {
        dualPoolSnapshot(for: .gemini).percent(for: window)
    }

    public func claudePercentage(for window: QuotaDisplayWindow) -> Double? {
        dualPoolSnapshot(for: .claude).percent(for: window)
    }

    public var effectiveGeminiPercentage: Double? {
        if let groups = quotaGroups {
            for group in groups {
                let name = group.displayName.lowercased()
                let desc = (group.description ?? "").lowercased()
                if (name.contains("gemini") || desc.contains("gemini")) && !name.contains("argon") {
                    let b5 = group.buckets.first(where: { $0.isFiveHourWindow })?.percentage
                    let bw = group.buckets.first(where: { $0.isWeeklyWindow })?.percentage
                    if let eff = DualPoolWindowSnapshot(fiveHourPercent: b5, fiveHourResetTime: nil, weeklyPercent: bw, weeklyResetTime: nil).effectivePercent {
                        return eff
                    }
                }
            }
        }
        if let geminiPercentage { return geminiPercentage }
        let gModels = models.filter {
            let l = $0.name.lowercased()
            return l.contains("gemini") && !l.hasPrefix("tab_")
        }
        guard !gModels.isEmpty else { return nil }
        return gModels.map(\.percentage).min()
    }

    public var effectiveClaudePercentage: Double? {
        if let groups = quotaGroups {
            for group in groups {
                let name = group.displayName.lowercased()
                let desc = (group.description ?? "").lowercased()
                if name.contains("claude") || desc.contains("claude") || name.contains("3p") || desc.contains("3p") {
                    let b5 = group.buckets.first(where: { $0.isFiveHourWindow })?.percentage
                    let bw = group.buckets.first(where: { $0.isWeeklyWindow })?.percentage
                    if let eff = DualPoolWindowSnapshot(fiveHourPercent: b5, fiveHourResetTime: nil, weeklyPercent: bw, weeklyResetTime: nil).effectivePercent {
                        return eff
                    }
                }
            }
        }
        if let claudePercentage { return claudePercentage }
        let cModels = models.filter {
            let l = $0.name.lowercased()
            return (l.contains("claude") || l.contains("gpt")) && !l.hasPrefix("tab_")
        }
        guard !cModels.isEmpty else { return nil }
        return cModels.map(\.percentage).min()
    }

    /// True if any non-full bucket's reset window has already elapsed since `lastUpdated`,
    /// signaling that cached quota data is stale and should be refreshed.
    public func hasExpiredResetWindow(now: Date = Date()) -> Bool {
        guard lastUpdated > 0 else { return false }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        let updatedDate = Date(timeIntervalSince1970: TimeInterval(lastUpdated))
        for group in quotaGroups ?? [] {
            for bucket in group.buckets where bucket.percentage < 99.9 && !bucket.resetTime.isEmpty {
                if let resetDate = isoFrac.date(from: bucket.resetTime) ?? isoPlain.date(from: bucket.resetTime),
                   resetDate <= now,
                   updatedDate < resetDate {
                    return true
                }
            }
        }
        return false
    }

    public var normalizedTier: SubscriptionTier {
        SubscriptionTier.from(raw: subscriptionTier ?? rawTier)
    }

    public var earliestResetDate: Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        var dates: [Date] = []
        for group in quotaGroups ?? [] {
            for bucket in group.buckets where !bucket.resetTime.isEmpty {
                if let d = iso.date(from: bucket.resetTime) ?? isoPlain.date(from: bucket.resetTime) {
                    dates.append(d)
                }
            }
        }
        for model in models {
            if let rt = model.resetTime, !rt.isEmpty,
               let d = iso.date(from: rt) ?? isoPlain.date(from: rt) {
                dates.append(d)
            }
        }
        let now = Date()
        return dates.filter { $0 > now }.min()
    }
}

public enum SubscriptionTier: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case ultra = "ULTRA"
    case pro = "PRO"
    case enterprise = "ENTERPRISE"
    case free = "FREE"

    public var id: String { rawValue }

    public var rank: Int {
        switch self {
        case .ultra: return 4
        case .pro: return 3
        case .enterprise: return 2
        case .free: return 1
        }
    }

    public static func from(raw: String?) -> SubscriptionTier {
        guard let raw else { return .free }
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.contains("ULTRA") || upper.contains("HELIUM") {
            return .ultra
        }
        if upper.contains("ENTERPRISE") || upper.contains("PAYGO") {
            return .enterprise
        }
        if upper.contains("PRO") || upper.contains("PREMIUM") || upper.contains("STANDARD") {
            return .pro
        }
        return .free
    }
}

// MARK: - Account

public struct Account: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var email: String
    public var name: String?
    public var priority: Int
    public var token: TokenInfo
    public var deviceProfile: DeviceProfile?
    public var quota: QuotaSummary?
    public var tags: [String]
    public var disabled: Bool
    public var disabledReason: String?
    public var disabledAt: Int64?
    public var banned: Bool
    public var bannedReason: String?
    public var bannedAt: Int64?
    public var bannedCode: String?
    public var validationBlocked: Bool
    public var validationBlockedUntil: Int64?
    public var validationUrl: String?
    public var banAppealUrl: String?
    public var banCheckedAt: Int64?
    public var createdAt: Int64
    public var lastUsed: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case email
        case name
        case priority
        case token
        case deviceProfile = "device_profile"
        case quota
        case tags
        case disabled
        case disabledReason = "disabled_reason"
        case disabledAt = "disabled_at"
        case banned
        case bannedReason = "banned_reason"
        case bannedAt = "banned_at"
        case bannedCode = "banned_code"
        case validationBlocked = "validation_blocked"
        case validationBlockedUntil = "validation_blocked_until"
        case validationUrl = "validation_url"
        case banAppealUrl = "ban_appeal_url"
        case banCheckedAt = "ban_checked_at"
        case createdAt = "created_at"
        case lastUsed = "last_used"
    }

    public init(
        id: String = UUID().uuidString,
        email: String,
        name: String? = nil,
        priority: Int = 50,
        token: TokenInfo,
        deviceProfile: DeviceProfile? = nil,
        quota: QuotaSummary? = nil,
        tags: [String] = [],
        disabled: Bool = false,
        disabledReason: String? = nil,
        disabledAt: Int64? = nil,
        banned: Bool = false,
        bannedReason: String? = nil,
        bannedAt: Int64? = nil,
        bannedCode: String? = nil,
        validationBlocked: Bool = false,
        validationBlockedUntil: Int64? = nil,
        validationUrl: String? = nil,
        banAppealUrl: String? = nil,
        banCheckedAt: Int64? = nil,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970),
        lastUsed: Int64 = 0
    ) {
        self.id = id
        self.email = email
        self.name = name
        self.priority = min(max(priority, 1), 100)
        self.token = token
        self.deviceProfile = deviceProfile
        self.quota = quota
        self.tags = tags
        self.disabled = disabled
        self.disabledReason = disabledReason
        self.disabledAt = disabledAt
        self.banned = banned
        self.bannedReason = bannedReason
        self.bannedAt = bannedAt
        self.bannedCode = bannedCode
        self.validationBlocked = validationBlocked
        self.validationBlockedUntil = validationBlockedUntil
        self.validationUrl = validationUrl
        self.banAppealUrl = banAppealUrl
        self.banCheckedAt = banCheckedAt
        self.createdAt = createdAt
        self.lastUsed = lastUsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        email = try c.decode(String.self, forKey: .email)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        priority = min(max(try c.decodeIfPresent(Int.self, forKey: .priority) ?? 50, 1), 100)
        token = try c.decode(TokenInfo.self, forKey: .token)
        deviceProfile = try c.decodeIfPresent(DeviceProfile.self, forKey: .deviceProfile)
        quota = try c.decodeIfPresent(QuotaSummary.self, forKey: .quota)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        disabled = try c.decodeIfPresent(Bool.self, forKey: .disabled) ?? false
        disabledReason = try c.decodeIfPresent(String.self, forKey: .disabledReason)
        disabledAt = try c.decodeIfPresent(Int64.self, forKey: .disabledAt)
        banned = try c.decodeIfPresent(Bool.self, forKey: .banned) ?? false
        bannedReason = try c.decodeIfPresent(String.self, forKey: .bannedReason)
        bannedAt = try c.decodeIfPresent(Int64.self, forKey: .bannedAt)
        bannedCode = try c.decodeIfPresent(String.self, forKey: .bannedCode)
        validationBlocked = try c.decodeIfPresent(Bool.self, forKey: .validationBlocked) ?? false
        validationBlockedUntil = try c.decodeIfPresent(Int64.self, forKey: .validationBlockedUntil)
        validationUrl = try c.decodeIfPresent(String.self, forKey: .validationUrl)
        banAppealUrl = try c.decodeIfPresent(String.self, forKey: .banAppealUrl)
        banCheckedAt = try c.decodeIfPresent(Int64.self, forKey: .banCheckedAt)
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? Int64(Date().timeIntervalSince1970)
        lastUsed = try c.decodeIfPresent(Int64.self, forKey: .lastUsed) ?? 0
    }

    public var isRestricted: Bool {
        disabled || banned || validationBlocked || (quota?.isForbidden == true)
    }

    public var restrictionBadgeText: String? {
        if banned { return "已封禁" }
        if validationBlocked { return "需验证" }
        if quota?.isForbidden == true { return "拒绝访问" }
        if disabled { return "已禁用" }
        return nil
    }

    public var restrictionReason: String? {
        if banned {
            if let reason = bannedReason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
                return reason
            }
            if let code = bannedCode, !code.isEmpty {
                return "账号已被封禁 (\(code))"
            }
            return "账号已被封禁 (TOS_VIOLATION)"
        }
        if quota?.isForbidden == true {
            return quota?.forbiddenReason ?? "Forbidden (403)"
        }
        if validationBlocked {
            return "账号需要人机验证 (403)"
        }
        if disabled {
            return disabledReason ?? "账号已禁用"
        }
        return nil
    }

    public var displayTitle: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return email.split(separator: "@").first.map(String.init) ?? email
    }

    public var tier: SubscriptionTier {
        quota?.normalizedTier ?? .free
    }
}

public struct AccountSummary: Codable, Equatable, Sendable {
    public var id: String
    public var email: String
    public var name: String?
    public var priority: Int
    public var disabled: Bool
    public var tags: [String]
    public var createdAt: Int64
    public var lastUsed: Int64

    enum CodingKeys: String, CodingKey {
        case id, email, name, priority, disabled, tags
        case createdAt = "created_at"
        case lastUsed = "last_used"
    }

    public init(from account: Account) {
        self.id = account.id
        self.email = account.email
        self.name = account.name
        self.priority = account.priority
        self.disabled = account.disabled
        self.tags = account.tags
        self.createdAt = account.createdAt
        self.lastUsed = account.lastUsed
    }
}

public struct AccountIndexFile: Codable, Equatable, Sendable {
    public var version: String
    public var accounts: [AccountSummary]
    public var currentAccountId: String?
    public var currentClassicAccountId: String?
    public var currentIdeAccountId: String?
    public var currentAgyAccountId: String?
    public var currentAcpAccountId: String?

    enum CodingKeys: String, CodingKey {
        case version
        case accounts
        case currentAccountId = "current_account_id"
        case currentClassicAccountId = "current_classic_account_id"
        case currentIdeAccountId = "current_ide_account_id"
        case currentAgyAccountId = "current_agy_account_id"
        case currentAcpAccountId = "current_acp_account_id"
    }

    public init(
        version: String = "2.0",
        accounts: [AccountSummary] = [],
        currentAccountId: String? = nil,
        currentClassicAccountId: String? = nil,
        currentIdeAccountId: String? = nil,
        currentAgyAccountId: String? = nil,
        currentAcpAccountId: String? = nil
    ) {
        self.version = version
        self.accounts = accounts
        self.currentAccountId = currentAccountId
        self.currentClassicAccountId = currentClassicAccountId
        self.currentIdeAccountId = currentIdeAccountId
        self.currentAgyAccountId = currentAgyAccountId
        self.currentAcpAccountId = currentAcpAccountId
    }
}

public struct AccountBackupBundle: Codable, Sendable {
    public var formatVersion: String
    public var exportedAt: Int64
    public var source: String
    public var accounts: [Account]

    enum CodingKeys: String, CodingKey {
        case formatVersion = "format_version"
        case exportedAt = "exported_at"
        case source
        case accounts
    }

    public init(accounts: [Account], exportedAt: Int64 = Int64(Date().timeIntervalSince1970)) {
        self.formatVersion = "1.0"
        self.exportedAt = exportedAt
        self.source = "AntigravityManager-Swift"
        self.accounts = accounts
    }
}
