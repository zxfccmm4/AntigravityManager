import AntigravityDomain
import AntigravityInfra
import Foundation

public struct QuotaRefreshOutcome: Sendable {
    public let account: Account
    public let transientWarning: String?

    public init(account: Account, transientWarning: String?) {
        self.account = account
        self.transientWarning = transientWarning
    }
}

public struct BatchRefreshSummary: Sendable {
    public let succeeded: Int
    public let total: Int

    public init(succeeded: Int, total: Int) {
        self.succeeded = succeeded
        self.total = total
    }
}

public struct QuotaService: Sendable {
    public let store: AccountStore
    public let oauthClient: OAuthClient
    public let quotaClient: QuotaClient

    public init(store: AccountStore, oauthClient: OAuthClient, quotaClient: QuotaClient) {
        self.store = store
        self.oauthClient = oauthClient
        self.quotaClient = quotaClient
    }

    public func refreshQuota(accountId: String) async throws -> QuotaRefreshOutcome {
        var acc = try await store.loadAccount(id: accountId)
        let profile = OAuthClientProfile.from(key: acc.token.oauthClientKey)

        var didRefreshToken = false
        if acc.token.isExpiredOrExpiringSoon {
            let refreshed = try await oauthClient.refreshAccessToken(refreshToken: acc.token.refreshToken, profile: profile)
            acc.token.accessToken = refreshed.accessToken
            acc.token.expiresIn = refreshed.expiresIn
            acc.token.expiryTimestamp = refreshed.expiryTimestamp
            if let idt = refreshed.idToken { acc.token.idToken = idt }
            didRefreshToken = true
        }

        var meta = await quotaClient.fetchProjectAndTier(accessToken: acc.token.accessToken)
        if let pid = meta.projectId { acc.token.projectId = pid }

        var warning: String?
        var result = await quotaClient.fetchQuotaSafe(accessToken: acc.token.accessToken, projectId: acc.token.projectId)

        // If upstream rejected the access token with 401 before expiry, force-refresh once and retry
        // instead of prematurely disabling a valid account.
        if case .unauthorized = result, !didRefreshToken {
            do {
                let refreshed = try await oauthClient.refreshAccessToken(refreshToken: acc.token.refreshToken, profile: profile)
                acc.token.accessToken = refreshed.accessToken
                acc.token.expiresIn = refreshed.expiresIn
                acc.token.expiryTimestamp = refreshed.expiryTimestamp
                if let idt = refreshed.idToken { acc.token.idToken = idt }
                meta = await quotaClient.fetchProjectAndTier(accessToken: acc.token.accessToken)
                if let pid = meta.projectId { acc.token.projectId = pid }
                result = await quotaClient.fetchQuotaSafe(accessToken: acc.token.accessToken, projectId: acc.token.projectId)
            } catch {
                result = .needDisable(reason: "Token 已过期或被撤销 (401)", isForbidden: false, validationURL: nil)
            }
        }

        switch result {
        case .success(var summary):
            if summary.subscriptionTier == nil { summary.subscriptionTier = meta.tier ?? acc.quota?.subscriptionTier }
            if summary.rawTier == nil { summary.rawTier = meta.rawTier ?? acc.quota?.rawTier }
            acc.quota = summary
        case .unauthorized:
            acc.disabled = true
            acc.disabledReason = "Token 已过期或被撤销 (401)"
            acc.disabledAt = Int64(Date().timeIntervalSince1970)
            var q = acc.quota ?? QuotaSummary()
            q.lastUpdated = Int64(Date().timeIntervalSince1970)
            acc.quota = q
        case .needDisable(let reason, let isForbidden, let validationURL):
            if let validationURL {
                acc.validationBlocked = true
                acc.validationUrl = validationURL
            } else {
                acc.disabled = true
                acc.disabledReason = reason
                acc.disabledAt = Int64(Date().timeIntervalSince1970)
            }
            var q = acc.quota ?? QuotaSummary()
            q.isForbidden = isForbidden
            q.forbiddenReason = isForbidden ? reason : q.forbiddenReason
            q.lastUpdated = Int64(Date().timeIntervalSince1970)
            acc.quota = q
        case .transientError(let msg):
            warning = "\(acc.email) 配额刷新暂不可用: \(msg)"
        }

        try await store.saveAccount(acc)
        return QuotaRefreshOutcome(account: acc, transientWarning: warning)
    }

    public func refreshAllQuotas(accountIds: [String], maxConcurrency: Int) async -> BatchRefreshSummary {
        let concurrency = max(1, min(maxConcurrency, 8))
        var successCount = 0

        await withTaskGroup(of: Bool.self) { group in
            var active = 0
            for id in accountIds {
                if active >= concurrency {
                    if let ok = await group.next(), ok { successCount += 1 }
                    active -= 1
                }
                active += 1
                group.addTask {
                    do {
                        _ = try await self.refreshQuota(accountId: id)
                        return true
                    } catch {
                        return false
                    }
                }
            }
            for await ok in group where ok {
                successCount += 1
            }
        }

        return BatchRefreshSummary(succeeded: successCount, total: accountIds.count)
    }

    public func probeBan(accountId: String) async throws -> (account: Account, outcome: BanProbeOutcome) {
        var acc = try await store.loadAccount(id: accountId)
        if acc.token.isExpiredOrExpiringSoon {
            let profile = OAuthClientProfile.from(key: acc.token.oauthClientKey)
            let refreshed = try await oauthClient.refreshAccessToken(refreshToken: acc.token.refreshToken, profile: profile)
            acc.token.accessToken = refreshed.accessToken
            acc.token.expiryTimestamp = refreshed.expiryTimestamp
        }

        let outcome = await quotaClient.probeAccountBan(accessToken: acc.token.accessToken, projectId: acc.token.projectId)
        switch outcome {
        case .banned(let info):
            acc.banned = true
            acc.bannedCode = info.code
            acc.bannedReason = info.message
            acc.bannedAt = Int64(Date().timeIntervalSince1970)
            acc.banAppealUrl = info.appealURL
        case .notBanned:
            acc.banned = false
            acc.bannedCode = nil
            acc.bannedReason = nil
            acc.bannedAt = nil
            acc.banAppealUrl = nil
        case .unknown:
            break
        }

        try await store.saveAccount(acc)
        return (acc, outcome)
    }
}
