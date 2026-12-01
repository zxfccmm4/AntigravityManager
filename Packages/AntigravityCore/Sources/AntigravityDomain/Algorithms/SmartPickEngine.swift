import Foundation

public struct AccountSelectionFilter: Sendable {
    public var strategy: SwitchStrategy
    public var preferPool: ModelPoolPreference
    public var requiredTag: String?
    public var healthyOnly: Bool
    public var minQuotaPercentage: Double?
    public var excludeAccountIds: Set<String>

    public init(
        strategy: SwitchStrategy = .maxQuota,
        preferPool: ModelPoolPreference = .balanced,
        requiredTag: String? = nil,
        healthyOnly: Bool = true,
        minQuotaPercentage: Double? = nil,
        excludeAccountIds: Set<String> = []
    ) {
        self.strategy = strategy
        self.preferPool = preferPool
        self.requiredTag = requiredTag
        self.healthyOnly = healthyOnly
        self.minQuotaPercentage = minQuotaPercentage
        self.excludeAccountIds = excludeAccountIds
    }
}

public struct SmartPickRecommendation: Equatable, Hashable, Sendable {
    public let account: Account
    public let effectiveScore: Double
    public let reason: String

    public init(account: Account, effectiveScore: Double, reason: String) {
        self.account = account
        self.effectiveScore = effectiveScore
        self.reason = reason
    }
}

public enum SmartPickEngine: Sendable {
    public static func effectiveQuota(for account: Account, preference: ModelPoolPreference) -> Double {
        guard let quota = account.quota else { return 0 }
        let g = quota.effectiveGeminiPercentage
        let c = quota.effectiveClaudePercentage
        switch preference {
        case .claude:
            return c ?? g ?? 0
        case .gemini:
            return g ?? c ?? 0
        case .balanced:
            switch (g, c) {
            case let (gv?, cv?): return (gv * 0.5 + cv * 0.5)
            case let (gv?, nil): return gv
            case let (nil, cv?): return cv
            case (nil, nil): return 0
            }
        }
    }

    public static func pickBest(
        from accounts: [Account],
        filter: AccountSelectionFilter = AccountSelectionFilter()
    ) -> SmartPickRecommendation? {
        let candidates = accounts.filter { acc in
            if filter.excludeAccountIds.contains(acc.id) { return false }
            if filter.healthyOnly && acc.isRestricted { return false }
            if let tag = filter.requiredTag?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty {
                if !acc.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                    return false
                }
            }
            if let minQ = filter.minQuotaPercentage {
                if effectiveQuota(for: acc, preference: filter.preferPool) < minQ {
                    return false
                }
            }
            return true
        }

        guard !candidates.isEmpty else { return nil }

        let chosen: Account
        let reason: String

        switch filter.strategy {
        case .maxQuota:
            chosen = candidates.max { a, b in
                let qa = effectiveQuota(for: a, preference: filter.preferPool)
                let qb = effectiveQuota(for: b, preference: filter.preferPool)
                if qa != qb { return qa < qb }
                if a.tier.rank != b.tier.rank { return a.tier.rank < b.tier.rank }
                return a.lastUsed > b.lastUsed
            }!
            let pct = Int(effectiveQuota(for: chosen, preference: filter.preferPool).rounded())
            reason = "剩余配额最高（\(pct)%）"

        case .expiringSoon:
            let withQuota = candidates.filter { effectiveQuota(for: $0, preference: filter.preferPool) >= 5.0 }
            let pool = withQuota.isEmpty ? candidates : withQuota
            chosen = pool.min { a, b in
                let da = a.quota?.earliestResetDate ?? .distantFuture
                let db = b.quota?.earliestResetDate ?? .distantFuture
                if da != db { return da < db }
                return effectiveQuota(for: a, preference: filter.preferPool) > effectiveQuota(for: b, preference: filter.preferPool)
            }!
            reason = "临近配额重置窗口，优先消化余量"

        case .tierFirst:
            chosen = candidates.max { a, b in
                if a.tier.rank != b.tier.rank { return a.tier.rank < b.tier.rank }
                let qa = effectiveQuota(for: a, preference: filter.preferPool)
                let qb = effectiveQuota(for: b, preference: filter.preferPool)
                if qa != qb { return qa < qb }
                return a.priority < b.priority
            }!
            reason = "\(chosen.tier.rawValue) 等级优先且余量充足"

        case .leastUsed:
            let healthyWithQuota = candidates.filter { effectiveQuota(for: $0, preference: filter.preferPool) > 0 }
            let pool = healthyWithQuota.isEmpty ? candidates : healthyWithQuota
            chosen = pool.min { a, b in
                if a.lastUsed != b.lastUsed { return a.lastUsed < b.lastUsed }
                return effectiveQuota(for: a, preference: filter.preferPool) > effectiveQuota(for: b, preference: filter.preferPool)
            }!
            reason = "最久未使用（LRU 均衡轮换）"

        case .priority:
            chosen = candidates.max { a, b in
                if a.priority != b.priority { return a.priority < b.priority }
                return effectiveQuota(for: a, preference: filter.preferPool) < effectiveQuota(for: b, preference: filter.preferPool)
            }!
            reason = "自定义优先级最高（P\(chosen.priority)）"

        case .random:
            let withQuota = candidates.filter { effectiveQuota(for: $0, preference: filter.preferPool) > 0 }
            let pool = withQuota.isEmpty ? candidates : withQuota
            chosen = pool.randomElement() ?? candidates[0]
            reason = "从可用池中随机均衡选取"
        }

        let score = effectiveQuota(for: chosen, preference: filter.preferPool)
        return SmartPickRecommendation(account: chosen, effectiveScore: score, reason: reason)
    }

    public static func sort(
        _ accounts: [Account],
        by order: AccountSortOrder,
        preference: ModelPoolPreference = .balanced
    ) -> [Account] {
        accounts.sorted { a, b in
            switch order {
            case .quotaDesc:
                let qa = effectiveQuota(for: a, preference: preference)
                let qb = effectiveQuota(for: b, preference: preference)
                return qa != qb ? qa > qb : a.email.lowercased() < b.email.lowercased()
            case .quotaAsc:
                let qa = effectiveQuota(for: a, preference: preference)
                let qb = effectiveQuota(for: b, preference: preference)
                return qa != qb ? qa < qb : a.email.lowercased() < b.email.lowercased()
            case .priorityDesc:
                return a.priority != b.priority ? a.priority > b.priority : a.email.lowercased() < b.email.lowercased()
            case .lastUsedAsc:
                return a.lastUsed != b.lastUsed ? a.lastUsed < b.lastUsed : a.email.lowercased() < b.email.lowercased()
            case .lastUsedDesc:
                return a.lastUsed != b.lastUsed ? a.lastUsed > b.lastUsed : a.email.lowercased() < b.email.lowercased()
            case .createdAtDesc:
                return a.createdAt != b.createdAt ? a.createdAt > b.createdAt : a.email.lowercased() < b.email.lowercased()
            case .emailAsc:
                return a.email.lowercased() < b.email.lowercased()
            }
        }
    }
}
