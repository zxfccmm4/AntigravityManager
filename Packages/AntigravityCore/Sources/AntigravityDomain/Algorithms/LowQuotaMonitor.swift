import Foundation

public enum LowQuotaPoolKind: String, Codable, Equatable, Hashable, Sendable {
    case gemini5h
    case claude5h

    public var displayName: String {
        switch self {
        case .gemini5h: return "Gemini 5h"
        case .claude5h: return "Claude 5h"
        }
    }

    public var poolPreference: ModelPoolPreference {
        switch self {
        case .gemini5h: return .gemini
        case .claude5h: return .claude
        }
    }
}

public struct LowQuotaBreach: Equatable, Hashable, Identifiable, Sendable {
    public var id: String { pool.rawValue }
    public let pool: LowQuotaPoolKind
    public let currentPercent: Double
    public let resetTimeISO: String?

    public init(pool: LowQuotaPoolKind, currentPercent: Double, resetTimeISO: String?) {
        self.pool = pool
        self.currentPercent = currentPercent
        self.resetTimeISO = resetTimeISO
    }

    public var formattedSummary: String {
        let pctStr: String
        if currentPercent <= 0.001 {
            pctStr = "0%"
        } else if currentPercent < 10.0, abs(currentPercent - currentPercent.rounded()) >= 0.05 {
            pctStr = String(format: "%.1f%%", currentPercent)
        } else {
            pctStr = "\(Int(currentPercent.rounded()))%"
        }
        return "\(pool.displayName) \(pctStr)"
    }
}

public struct LowQuotaAlertPayload: Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let fingerprint: String
    public let account: Account
    public let affectedHosts: [TargetHost]
    public let switchTarget: TargetHost
    public let breaches: [LowQuotaBreach]
    public let thresholdPercent: Int
    public let recommendedCandidate: SmartPickRecommendation?
    public let autoSwitchEnabled: Bool
    public let autoSwitchDelaySeconds: Int
    public let isPreview: Bool

    public init(
        id: UUID = UUID(),
        fingerprint: String,
        account: Account,
        affectedHosts: [TargetHost],
        switchTarget: TargetHost,
        breaches: [LowQuotaBreach],
        thresholdPercent: Int,
        recommendedCandidate: SmartPickRecommendation?,
        autoSwitchEnabled: Bool,
        autoSwitchDelaySeconds: Int,
        isPreview: Bool = false
    ) {
        self.id = id
        self.fingerprint = fingerprint
        self.account = account
        self.affectedHosts = affectedHosts
        self.switchTarget = switchTarget
        self.breaches = breaches
        self.thresholdPercent = thresholdPercent
        self.recommendedCandidate = recommendedCandidate
        self.autoSwitchEnabled = autoSwitchEnabled
        self.autoSwitchDelaySeconds = autoSwitchDelaySeconds
        self.isPreview = isPreview
    }

    public var breachSummaryText: String {
        breaches.map(\.formattedSummary).joined(separator: " · ")
    }

    public var scopeLabel: String {
        if switchTarget == .all {
            return "全部宿主"
        }
        if affectedHosts.count == 1, let host = affectedHosts.first {
            return host.fullTitle
        }
        return affectedHosts.map(\.displayName).joined(separator: " / ")
    }
}

/// Pure domain evaluator that checks active bound accounts' 5-hour quota windows
/// (Gemini 5h and Claude 5h) against the user's configured threshold and picks the
/// best replacement account whose breached 5h pool(s) are healthy.
public enum LowQuotaMonitor: Sendable {
    public static func fiveHourBreaches(for account: Account, thresholdPercent: Int) -> [LowQuotaBreach] {
        guard let quota = account.quota else { return [] }
        let threshold = Double(max(1, min(thresholdPercent, 50)))

        var breaches: [LowQuotaBreach] = []
        let gSnap = quota.dualPoolSnapshot(for: .gemini)
        if let g5 = gSnap.fiveHourPercent, g5 <= threshold {
            breaches.append(
                LowQuotaBreach(
                    pool: .gemini5h,
                    currentPercent: g5,
                    resetTimeISO: gSnap.fiveHourResetTime
                )
            )
        }

        let cSnap = quota.dualPoolSnapshot(for: .claude)
        if let c5 = cSnap.fiveHourPercent, c5 <= threshold {
            breaches.append(
                LowQuotaBreach(
                    pool: .claude5h,
                    currentPercent: c5,
                    resetTimeISO: cSnap.fiveHourResetTime
                )
            )
        }

        return breaches
    }

    public static func fingerprint(
        accountId: String,
        breaches: [LowQuotaBreach],
        thresholdPercent: Int
    ) -> String {
        let parts = breaches
            .sorted(by: { $0.pool.rawValue < $1.pool.rawValue })
            .map { "\($0.pool.rawValue):\($0.resetTimeISO ?? "none")" }
            .joined(separator: ",")
        return "\(accountId)|t=\(thresholdPercent)|\(parts)"
    }

    public static func evaluate(
        accounts: [Account],
        hostStatuses: [HostActiveStatus],
        config: AppConfig,
        dismissedFingerprints: Set<String> = []
    ) -> LowQuotaAlertPayload? {
        guard config.lowQuotaAlertEnabled else { return nil }
        let threshold = max(1, min(config.autoSwitchThresholdPercent, 50))

        let accountById = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let accountByEmail = Dictionary(accounts.map { ($0.email.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })

        // Match bound hosts to accounts, prioritizing running hosts first.
        var hostsByAccountId: [String: [TargetHost]] = [:]
        var accountOrder: [String] = []
        var totalBoundHosts = 0

        let orderedStatuses = hostStatuses.sorted { lhs, rhs in
            if lhs.running != rhs.running { return lhs.running && !rhs.running }
            return lhs.installed && !rhs.installed
        }

        for status in orderedStatuses where status.installed {
            let matched: Account? = status.matchedAccountId.flatMap { accountById[$0] }
                ?? status.activeEmail.flatMap { accountByEmail[$0.lowercased()] }
            guard let acc = matched else { continue }
            totalBoundHosts += 1
            if hostsByAccountId[acc.id] == nil {
                accountOrder.append(acc.id)
            }
            hostsByAccountId[acc.id, default: []].append(status.host)
        }

        for accountId in accountOrder {
            guard let account = accountById[accountId] else { continue }
            let breaches = fiveHourBreaches(for: account, thresholdPercent: threshold)
            guard !breaches.isEmpty else { continue }

            let fp = fingerprint(accountId: account.id, breaches: breaches, thresholdPercent: threshold)
            if dismissedFingerprints.contains(fp) {
                continue
            }

            let affectedHosts = hostsByAccountId[account.id] ?? []
            let switchTarget: TargetHost
            if totalBoundHosts > 0 && affectedHosts.count >= totalBoundHosts {
                switchTarget = .all
            } else if affectedHosts.count == 1, let single = affectedHosts.first {
                switchTarget = single
            } else {
                switchTarget = .all
            }

            let candidate = pickReplacementCandidate(
                from: accounts,
                excludingAccountId: account.id,
                breaches: breaches,
                thresholdPercent: threshold,
                config: config
            )

            return LowQuotaAlertPayload(
                fingerprint: fp,
                account: account,
                affectedHosts: affectedHosts,
                switchTarget: switchTarget,
                breaches: breaches,
                thresholdPercent: threshold,
                recommendedCandidate: candidate,
                autoSwitchEnabled: config.autoSwitchOnDepleted,
                autoSwitchDelaySeconds: config.lowQuotaAutoSwitchDelaySeconds,
                isPreview: false
            )
        }

        return nil
    }

    /// Returns active account IDs whose 5h pools have recovered above threshold so any prior snooze can be cleared.
    public static func recoveredAccountIds(
        accounts: [Account],
        thresholdPercent: Int
    ) -> Set<String> {
        var recovered = Set<String>()
        for acc in accounts {
            if acc.quota != nil && fiveHourBreaches(for: acc, thresholdPercent: thresholdPercent).isEmpty {
                recovered.insert(acc.id)
            }
        }
        return recovered
    }

    public static func pickReplacementCandidate(
        from accounts: [Account],
        excludingAccountId: String,
        breaches: [LowQuotaBreach],
        thresholdPercent: Int,
        config: AppConfig
    ) -> SmartPickRecommendation? {
        let threshold = Double(max(1, min(thresholdPercent, 50)))
        let poolPref: ModelPoolPreference = breaches.count == 1
            ? breaches[0].pool.poolPreference
            : config.defaultPoolPreference

        // Prefer accounts whose breached 5h window(s) are strictly above threshold.
        let qualifyingAccounts = accounts.filter { candidate in
            guard candidate.id != excludingAccountId, !candidate.isRestricted else { return false }
            guard let quota = candidate.quota else { return false }
            for breach in breaches {
                let pct: Double? = switch breach.pool {
                case .gemini5h: quota.dualPoolSnapshot(for: .gemini).fiveHourPercent
                case .claude5h: quota.dualPoolSnapshot(for: .claude).fiveHourPercent
                }
                guard let pct, pct > threshold else { return false }
            }
            return true
        }

        if let best = SmartPickEngine.pickBest(
            from: qualifyingAccounts,
            filter: AccountSelectionFilter(
                strategy: config.defaultStrategy,
                preferPool: poolPref,
                healthyOnly: true,
                excludeAccountIds: [excludingAccountId]
            )
        ) {
            return best
        }

        // Fallback to any other healthy account if none has fresh quota metadata yet.
        return SmartPickEngine.pickBest(
            from: accounts,
            filter: AccountSelectionFilter(
                strategy: config.defaultStrategy,
                preferPool: poolPref,
                healthyOnly: true,
                excludeAccountIds: [excludingAccountId]
            )
        )
    }
}
