import AntigravityDomain
import AntigravityInfra
import Foundation

public struct AccountService: Sendable {
    public let store: AccountStore
    public let oauthClient: OAuthClient
    public let quotaClient: QuotaClient

    public init(store: AccountStore, oauthClient: OAuthClient, quotaClient: QuotaClient) {
        self.store = store
        self.oauthClient = oauthClient
        self.quotaClient = quotaClient
    }

    public func listAccounts() async -> [Account] {
        await store.listAccounts()
    }

    public func loadConfig() async -> AppConfig {
        await store.loadConfig()
    }

    public func saveConfig(_ config: AppConfig) async throws {
        try await store.saveConfig(config)
    }

    public func storageFootprintBytes() async -> UInt64 {
        await store.storageFootprintBytes()
    }

    public func loadDeviceHistory(accountId: String) async -> [DeviceProfileSnapshot] {
        await store.loadDeviceHistory(accountId: accountId)
    }

    public func addAccountWithRefreshToken(
        refreshToken: String,
        profile: OAuthClientProfile = .standard,
        tags: [String] = []
    ) async throws -> Account {
        let token = try await oauthClient.refreshAccessToken(
            refreshToken: refreshToken.trimmingCharacters(in: .whitespacesAndNewlines),
            profile: profile
        )
        return try await finalizeAccountCreation(token: token, tags: tags)
    }

    public func completeOAuthCode(
        rawCodeOrURL: String,
        redirectURI: String,
        profile: OAuthClientProfile = .standard,
        tags: [String] = []
    ) async throws -> Account {
        let code = OAuthClient.extractCode(from: rawCodeOrURL)
        let token = try await oauthClient.exchangeCode(code, redirectURI: redirectURI, profile: profile)
        return try await finalizeAccountCreation(token: token, tags: tags)
    }

    private func finalizeAccountCreation(token initialToken: TokenInfo, tags: [String]) async throws -> Account {
        let userInfo = try await oauthClient.fetchUserInfo(accessToken: initialToken.accessToken)
        var token = initialToken
        let projectMeta = await quotaClient.fetchProjectAndTier(accessToken: token.accessToken)
        token.projectId = projectMeta.projectId

        let quotaRes = await quotaClient.fetchQuotaSafe(accessToken: token.accessToken, projectId: token.projectId)
        var quotaSummary: QuotaSummary?
        var disabled = false
        var disabledReason: String?

        switch quotaRes {
        case .success(var summary):
            if summary.subscriptionTier == nil { summary.subscriptionTier = projectMeta.tier }
            if summary.rawTier == nil { summary.rawTier = projectMeta.rawTier }
            quotaSummary = summary
        case .needDisable(let reason, let isForbidden, _):
            disabled = true
            disabledReason = reason
            quotaSummary = QuotaSummary(
                subscriptionTier: projectMeta.tier,
                rawTier: projectMeta.rawTier,
                isForbidden: isForbidden,
                forbiddenReason: isForbidden ? reason : nil
            )
        case .unauthorized:
            disabled = true
            disabledReason = "Token 已过期或被撤销 (401)"
            quotaSummary = QuotaSummary(subscriptionTier: projectMeta.tier, rawTier: projectMeta.rawTier)
        case .transientError:
            quotaSummary = QuotaSummary(subscriptionTier: projectMeta.tier, rawTier: projectMeta.rawTier)
        }

        let cleanedTags = tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let newAccount = Account(
            email: userInfo.email,
            name: userInfo.displayName,
            priority: 50,
            token: token,
            deviceProfile: DeviceFingerprintGenerator.generateProfile(),
            quota: quotaSummary,
            tags: cleanedTags,
            disabled: disabled,
            disabledReason: disabledReason,
            disabledAt: disabled ? Int64(Date().timeIntervalSince1970) : nil
        )

        return try await store.upsertAccountByEmail(newAccount)
    }

    public func updateAccount(_ account: Account) async throws {
        try await store.saveAccount(account)
    }

    public func deleteAccounts(ids: [String]) async throws {
        try await store.deleteAccounts(ids: ids)
    }

    public func reorderAccounts(ids: [String]) async throws {
        try await store.reorderAccounts(orderedIds: ids)
    }

    public func unblockAccount(id: String) async throws -> Account {
        var acc = try await store.loadAccount(id: id)
        acc.disabled = false
        acc.disabledReason = nil
        acc.disabledAt = nil
        acc.validationBlocked = false
        acc.validationBlockedUntil = nil
        acc.validationUrl = nil
        acc.banned = false
        acc.bannedReason = nil
        acc.bannedCode = nil
        acc.bannedAt = nil
        if var q = acc.quota {
            q.isForbidden = false
            q.forbiddenReason = nil
            acc.quota = q
        }
        try await store.saveAccount(acc)
        return acc
    }

    public func setAccountDisabled(id: String, disabled: Bool, reason: String? = nil) async throws -> Account {
        var acc = try await store.loadAccount(id: id)
        acc.disabled = disabled
        acc.disabledReason = disabled ? (reason ?? "手动禁用") : nil
        acc.disabledAt = disabled ? Int64(Date().timeIntervalSince1970) : nil
        try await store.saveAccount(acc)
        return acc
    }

    public func bindNewDeviceProfile(
        accountId: String,
        profile: DeviceProfile,
        label: String = "Generated"
    ) async throws -> [DeviceProfileSnapshot] {
        try await store.bindDeviceProfile(profile, label: label, accountId: accountId)
    }

    public func exportBackup() async throws -> Data {
        try await store.exportBackupData()
    }

    public func importBackup(data: Data, overwriteExisting: Bool = true) async throws -> Int {
        try await store.importBackupData(data, overwriteExisting: overwriteExisting)
    }
}
