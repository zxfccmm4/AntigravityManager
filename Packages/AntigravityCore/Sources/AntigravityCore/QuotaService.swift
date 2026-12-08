import AntigravityDomain
import AntigravityInfra
import Foundation

public enum BanCheckPolicy: Sendable, Equatable {
    case always
    case ifStale(maxAgeSeconds: Int64)
    case never
}

public struct QuotaRefreshOutcome: Sendable {
    public let account: Account
    public let transientWarning: String?
    public let newlyBanned: Bool
    public let newlyRestricted: Bool

    public init(
        account: Account,
        transientWarning: String?,
        newlyBanned: Bool = false,
        newlyRestricted: Bool = false
    ) {
        self.account = account
        self.transientWarning = transientWarning
        self.newlyBanned = newlyBanned
        self.newlyRestricted = newlyRestricted
    }
}

public struct BatchRefreshSummary: Sendable {
    public let succeeded: Int
    public let total: Int
    public let updatedAccounts: [Account]
    public let newlyBannedAccounts: [Account]
    public let newlyRestrictedAccounts: [Account]

    public init(
        succeeded: Int,
        total: Int,
        updatedAccounts: [Account] = [],
        newlyBannedAccounts: [Account] = [],
        newlyRestrictedAccounts: [Account] = []
    ) {
        self.succeeded = succeeded
        self.total = total
        self.updatedAccounts = updatedAccounts
        self.newlyBannedAccounts = newlyBannedAccounts
        self.newlyRestrictedAccounts = newlyRestrictedAccounts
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

    public static func applyBanProbeOutcome(
        _ outcome: BanProbeOutcome,
        to acc: inout Account,
        now: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        switch outcome {
        case .banned(let info):
            acc.banned = true
            acc.bannedCode = info.code
            acc.bannedReason = info.message
            acc.bannedAt = acc.bannedAt ?? now
            acc.banAppealUrl = info.appealURL
            acc.banCheckedAt = now
            acc.validationBlocked = false
            acc.validationUrl = nil
        case .validationRequired(let url, _):
            acc.validationBlocked = true
            acc.validationUrl = url ?? acc.validationUrl
            acc.banned = false
            acc.bannedCode = nil
            acc.bannedReason = nil
            acc.bannedAt = nil
            acc.banAppealUrl = nil
            acc.banCheckedAt = now
        case .forbidden(let code, let message):
            acc.disabled = true
            acc.disabledReason = message
            acc.disabledAt = acc.disabledAt ?? now
            var q = acc.quota ?? QuotaSummary()
            q.isForbidden = true
            q.forbiddenReason = "\(code): \(message)"
            q.lastUpdated = now
            acc.quota = q
            acc.banCheckedAt = now
        case .notBanned:
            acc.banned = false
            acc.bannedCode = nil
            acc.bannedReason = nil
            acc.bannedAt = nil
            acc.banAppealUrl = nil
            acc.validationBlocked = false
            acc.validationUrl = nil
            if var q = acc.quota, q.isForbidden {
                q.isForbidden = false
                q.forbiddenReason = nil
                acc.quota = q
            }
            if acc.disabled && acc.disabledReason != "手动禁用" {
                acc.disabled = false
                acc.disabledReason = nil
                acc.disabledAt = nil
            }
            acc.banCheckedAt = now
        case .unauthorized, .unknown:
            break
        }
    }

    private static func shouldRunBanCheck(for account: Account, policy: BanCheckPolicy, now: Int64) -> Bool {
        switch policy {
        case .always:
            return true
        case .never:
            return false
        case .ifStale(let maxAge):
            guard let lastCheck = account.banCheckedAt else { return true }
            let effectiveMaxAge = account.banned ? max(maxAge, 3600) : maxAge
            return (now - lastCheck) >= effectiveMaxAge
        }
    }

    public func refreshQuota(
        accountId: String,
        banCheckPolicy: BanCheckPolicy = .always,
        includeModels: Bool = true,
        persist: Bool = true
    ) async throws -> QuotaRefreshOutcome {
        var acc = try await store.loadAccount(id: accountId)
        let wasBanned = acc.banned
        let wasRestricted = acc.isRestricted
        let now = Int64(Date().timeIntervalSince1970)
        let profile = OAuthClientProfile.from(key: acc.token.oauthClientKey)

        var didRefreshToken = false
        if acc.token.isExpiredOrExpiringSoon {
            do {
                let refreshed = try await oauthClient.refreshAccessToken(
                    refreshToken: acc.token.refreshToken,
                    profile: profile
                )
                acc.token.accessToken = refreshed.accessToken
                acc.token.expiresIn = refreshed.expiresIn
                acc.token.expiryTimestamp = refreshed.expiryTimestamp
                if let idt = refreshed.idToken { acc.token.idToken = idt }
                didRefreshToken = true
            } catch let OAuthError.httpError(status, body) where OAuthClient.isPermanentRevocationError(status: status, body: body) {
                acc.disabled = true
                acc.disabledReason = "OAuth 凭据已失效或被撤销 (HTTP \(status))"
                acc.disabledAt = acc.disabledAt ?? now
                if persist {
                    try await store.saveAccount(acc)
                }
                return QuotaRefreshOutcome(
                    account: acc,
                    transientWarning: nil,
                    newlyBanned: false,
                    newlyRestricted: !wasRestricted && acc.isRestricted
                )
            }
        }

        let hasProjectId = !(acc.token.projectId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasTier = !(acc.quota?.subscriptionTier?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let tierStale = (now - (acc.quota?.lastUpdated ?? 0)) > 21_600
        let needsLoadCodeAssist = !hasProjectId || !hasTier || tierStale
        let runBanCheck = Self.shouldRunBanCheck(for: acc, policy: banCheckPolicy, now: now)
        let cachedModelNames = acc.quota?.models.map(\.name) ?? []

        var meta: (projectId: String?, tier: String?, rawTier: String?) = (acc.token.projectId, nil, nil)
        var result: QuotaFetchResult
        var banOutcome: BanProbeOutcome?

        if !hasProjectId {
            // Only wait for loadCodeAssist serially when projectId has never been discovered yet.
            meta = await quotaClient.fetchProjectAndTier(accessToken: acc.token.accessToken)
            if let pid = meta.projectId { acc.token.projectId = pid }

            let token = acc.token.accessToken
            let pid = acc.token.projectId
            async let quotaTask = quotaClient.fetchQuotaSafe(accessToken: token, projectId: pid, includeModels: includeModels)
            async let banTask: BanProbeOutcome? = runBanCheck
                ? await quotaClient.probeAccountBan(accessToken: token, projectId: pid, availableModels: cachedModelNames)
                : nil
            (result, banOutcome) = await (quotaTask, banTask)
        } else {
            // Run quota fetch, optional tier refresh, and data-plane ban probe fully in parallel!
            let token = acc.token.accessToken
            let pid = acc.token.projectId
            async let quotaTask = quotaClient.fetchQuotaSafe(accessToken: token, projectId: pid, includeModels: includeModels)
            async let metaTask: (projectId: String?, tier: String?, rawTier: String?)? = needsLoadCodeAssist
                ? await quotaClient.fetchProjectAndTier(accessToken: token)
                : nil
            async let banTask: BanProbeOutcome? = runBanCheck
                ? await quotaClient.probeAccountBan(accessToken: token, projectId: pid, availableModels: cachedModelNames)
                : nil

            let (qRes, mRes, bRes) = await (quotaTask, metaTask, banTask)
            result = qRes
            banOutcome = bRes
            if let mRes {
                meta = mRes
                if let pid = mRes.projectId { acc.token.projectId = pid }
            }
        }

        // If upstream rejected the access token with 401 before expiry, force-refresh once and retry.
        let quotaUnauthorized: Bool = {
            if case .unauthorized = result { return true }
            return false
        }()
        let banUnauthorized = banOutcome == .unauthorized

        if (quotaUnauthorized || banUnauthorized), !didRefreshToken {
            do {
                let refreshed = try await oauthClient.refreshAccessToken(
                    refreshToken: acc.token.refreshToken,
                    profile: profile
                )
                acc.token.accessToken = refreshed.accessToken
                acc.token.expiresIn = refreshed.expiresIn
                acc.token.expiryTimestamp = refreshed.expiryTimestamp
                if let idt = refreshed.idToken { acc.token.idToken = idt }

                let token = acc.token.accessToken
                let pid = acc.token.projectId
                async let retryMeta: (projectId: String?, tier: String?, rawTier: String?)? = needsLoadCodeAssist
                    ? await quotaClient.fetchProjectAndTier(accessToken: token)
                    : nil
                async let retryQuota: QuotaFetchResult = quotaUnauthorized
                    ? await quotaClient.fetchQuotaSafe(accessToken: token, projectId: pid, includeModels: includeModels)
                    : result
                async let retryBan: BanProbeOutcome? = (runBanCheck && (banUnauthorized || quotaUnauthorized))
                    ? await quotaClient.probeAccountBan(accessToken: token, projectId: pid, availableModels: cachedModelNames)
                    : banOutcome

                let (m2, q2, b2) = await (retryMeta, retryQuota, retryBan)
                if let m2 {
                    meta = m2
                    if let newPid = m2.projectId { acc.token.projectId = newPid }
                }
                result = q2
                banOutcome = b2
            } catch let OAuthError.httpError(status, body) where OAuthClient.isPermanentRevocationError(status: status, body: body) {
                result = .needDisable(reason: "OAuth 凭据已失效或被撤销 (HTTP \(status))", isForbidden: false, validationURL: nil)
                banOutcome = nil
            } catch {
                result = .transientError("Token 刷新失败: \(error.localizedDescription)")
                banOutcome = nil
            }
        }

        var warning: String?
        let previousModels = acc.quota?.models ?? []
        var quotaMarkedRestricted = false

        switch result {
        case .success(var summary):
            if summary.subscriptionTier == nil { summary.subscriptionTier = meta.tier ?? acc.quota?.subscriptionTier }
            if summary.rawTier == nil { summary.rawTier = meta.rawTier ?? acc.quota?.rawTier }
            if summary.models.isEmpty && !previousModels.isEmpty {
                summary.models = previousModels
            }
            acc.quota = summary
        case .banned(let info):
            quotaMarkedRestricted = true
            Self.applyBanProbeOutcome(.banned(info), to: &acc, now: now)
            var q = acc.quota ?? QuotaSummary()
            q.lastUpdated = now
            acc.quota = q
        case .unauthorized:
            quotaMarkedRestricted = true
            acc.disabled = true
            acc.disabledReason = "Token 已过期或被撤销 (401)"
            acc.disabledAt = acc.disabledAt ?? now
            var q = acc.quota ?? QuotaSummary()
            q.lastUpdated = now
            acc.quota = q
        case .needDisable(let reason, let isForbidden, let validationURL):
            quotaMarkedRestricted = true
            if let validationURL {
                acc.validationBlocked = true
                acc.validationUrl = validationURL
            } else {
                acc.disabled = true
                acc.disabledReason = reason
                acc.disabledAt = acc.disabledAt ?? now
            }
            var q = acc.quota ?? QuotaSummary()
            q.isForbidden = isForbidden
            q.forbiddenReason = isForbidden ? reason : q.forbiddenReason
            q.lastUpdated = now
            acc.quota = q
        case .transientError(let msg):
            warning = "\(acc.email) 配额刷新暂不可用: \(msg)"
        }

        if let banOutcome {
            if banOutcome == .notBanned && quotaMarkedRestricted {
                acc.banCheckedAt = now
            } else {
                Self.applyBanProbeOutcome(banOutcome, to: &acc, now: now)
            }
        }

        if persist {
            try await store.saveAccount(acc)
        }
        return QuotaRefreshOutcome(
            account: acc,
            transientWarning: warning,
            newlyBanned: !wasBanned && acc.banned,
            newlyRestricted: !wasRestricted && acc.isRestricted
        )
    }

    public func refreshAllQuotas(
        accountIds: [String],
        maxConcurrency: Int,
        banCheckPolicy: BanCheckPolicy = .always,
        onAccountRefreshed: (@Sendable (Account) async -> Void)? = nil
    ) async -> BatchRefreshSummary {
        let concurrency = max(1, min(maxConcurrency, 16))
        var successCount = 0
        var updatedAccounts: [Account] = []
        var newlyBannedAccounts: [Account] = []
        var newlyRestrictedAccounts: [Account] = []

        await withTaskGroup(of: QuotaRefreshOutcome?.self) { group in
            var active = 0
            for id in accountIds {
                if active >= concurrency {
                    if let outcome = await group.next(), let resolved = outcome {
                        successCount += 1
                        updatedAccounts.append(resolved.account)
                        if resolved.newlyBanned { newlyBannedAccounts.append(resolved.account) }
                        if resolved.newlyRestricted { newlyRestrictedAccounts.append(resolved.account) }
                    }
                    active -= 1
                }
                active += 1
                group.addTask {
                    do {
                        let outcome = try await self.refreshQuota(
                            accountId: id,
                            banCheckPolicy: banCheckPolicy,
                            includeModels: true,
                            persist: false
                        )
                        if let onAccountRefreshed {
                            await onAccountRefreshed(outcome.account)
                        }
                        return outcome
                    } catch {
                        return nil
                    }
                }
            }
            for await outcome in group {
                if let resolved = outcome {
                    successCount += 1
                    updatedAccounts.append(resolved.account)
                    if resolved.newlyBanned { newlyBannedAccounts.append(resolved.account) }
                    if resolved.newlyRestricted { newlyRestrictedAccounts.append(resolved.account) }
                }
            }
        }

        if !updatedAccounts.isEmpty {
            try? await store.saveAccountsBatch(updatedAccounts)
        }

        return BatchRefreshSummary(
            succeeded: successCount,
            total: accountIds.count,
            updatedAccounts: updatedAccounts,
            newlyBannedAccounts: newlyBannedAccounts,
            newlyRestrictedAccounts: newlyRestrictedAccounts
        )
    }

    public func probeBan(
        accountId: String,
        persist: Bool = true
    ) async throws -> (account: Account, outcome: BanProbeOutcome) {
        var acc = try await store.loadAccount(id: accountId)
        let now = Int64(Date().timeIntervalSince1970)
        let profile = OAuthClientProfile.from(key: acc.token.oauthClientKey)
        var didRefreshToken = false

        if acc.token.isExpiredOrExpiringSoon {
            do {
                let refreshed = try await oauthClient.refreshAccessToken(
                    refreshToken: acc.token.refreshToken,
                    profile: profile
                )
                acc.token.accessToken = refreshed.accessToken
                acc.token.expiryTimestamp = refreshed.expiryTimestamp
                if let idt = refreshed.idToken { acc.token.idToken = idt }
                didRefreshToken = true
            } catch let OAuthError.httpError(status, body) where OAuthClient.isPermanentRevocationError(status: status, body: body) {
                acc.disabled = true
                acc.disabledReason = "OAuth 凭据已失效或被撤销 (HTTP \(status))"
                acc.disabledAt = acc.disabledAt ?? now
                if persist { try await store.saveAccount(acc) }
                return (acc, .unauthorized)
            }
        }

        let models = acc.quota?.models.map(\.name) ?? []
        var outcome = await quotaClient.probeAccountBan(
            accessToken: acc.token.accessToken,
            projectId: acc.token.projectId,
            availableModels: models
        )

        if outcome == .unauthorized && !didRefreshToken {
            do {
                let refreshed = try await oauthClient.refreshAccessToken(
                    refreshToken: acc.token.refreshToken,
                    profile: profile
                )
                acc.token.accessToken = refreshed.accessToken
                acc.token.expiryTimestamp = refreshed.expiryTimestamp
                if let idt = refreshed.idToken { acc.token.idToken = idt }
                outcome = await quotaClient.probeAccountBan(
                    accessToken: acc.token.accessToken,
                    projectId: acc.token.projectId,
                    availableModels: models
                )
            } catch let OAuthError.httpError(status, body) where OAuthClient.isPermanentRevocationError(status: status, body: body) {
                acc.disabled = true
                acc.disabledReason = "OAuth 凭据已失效或被撤销 (HTTP \(status))"
                acc.disabledAt = acc.disabledAt ?? now
                if persist { try await store.saveAccount(acc) }
                return (acc, .unauthorized)
            } catch {
                outcome = .unknown
            }
        }

        if outcome == .unauthorized {
            acc.disabled = true
            acc.disabledReason = "Token 已过期或被撤销 (401)"
            acc.disabledAt = acc.disabledAt ?? now
        } else {
            Self.applyBanProbeOutcome(outcome, to: &acc, now: now)
        }

        if persist {
            try await store.saveAccount(acc)
        }
        return (acc, outcome)
    }

    public func probeAllBans(
        accountIds: [String],
        maxConcurrency: Int = 12,
        onAccountUpdated: (@Sendable (Account) async -> Void)? = nil
    ) async -> BatchRefreshSummary {
        let concurrency = max(1, min(maxConcurrency, 16))
        var succeeded = 0
        var updatedAccounts: [Account] = []
        var newlyBannedAccounts: [Account] = []
        var newlyRestrictedAccounts: [Account] = []

        await withTaskGroup(of: (Account, Bool, Bool)?.self) { group in
            var active = 0
            for id in accountIds {
                if active >= concurrency {
                    if let res = await group.next(), let (acc, newBan, newRest) = res {
                        succeeded += 1
                        updatedAccounts.append(acc)
                        if newBan { newlyBannedAccounts.append(acc) }
                        if newRest { newlyRestrictedAccounts.append(acc) }
                    }
                    active -= 1
                }
                active += 1
                group.addTask {
                    guard let before = try? await self.store.loadAccount(id: id) else { return nil }
                    do {
                        let (after, _) = try await self.probeBan(accountId: id, persist: false)
                        if let onAccountUpdated {
                            await onAccountUpdated(after)
                        }
                        return (after, !before.banned && after.banned, !before.isRestricted && after.isRestricted)
                    } catch {
                        return nil
                    }
                }
            }
            for await res in group {
                if let (acc, newBan, newRest) = res {
                    succeeded += 1
                    updatedAccounts.append(acc)
                    if newBan { newlyBannedAccounts.append(acc) }
                    if newRest { newlyRestrictedAccounts.append(acc) }
                }
            }
        }

        if !updatedAccounts.isEmpty {
            try? await store.saveAccountsBatch(updatedAccounts)
        }

        return BatchRefreshSummary(
            succeeded: succeeded,
            total: accountIds.count,
            updatedAccounts: updatedAccounts,
            newlyBannedAccounts: newlyBannedAccounts,
            newlyRestrictedAccounts: newlyRestrictedAccounts
        )
    }
}
