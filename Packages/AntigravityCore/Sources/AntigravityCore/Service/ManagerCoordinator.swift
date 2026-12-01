import Foundation

public struct ManagerStateSnapshot: Sendable {
    public let accounts: [Account]
    public let hostStatuses: [HostActiveStatus]
    public let config: AppConfig
    public let recommendation: SmartPickRecommendation?
    public let todayTelemetry: TelemetrySnapshot
    public let isRefreshingAll: Bool
    public let lastRefreshDate: Date?
    public let statusMessage: String?

    public var healthyAccountCount: Int {
        accounts.filter { !$0.isRestricted }.count
    }

    public var avgGeminiPercentage: Double {
        let vals = accounts.compactMap { $0.isRestricted ? nil : $0.quota?.effectiveGeminiPercentage }
        guard !vals.isEmpty else { return 0 }
        return vals.reduce(0, +) / Double(vals.count)
    }

    public var avgClaudePercentage: Double {
        let vals = accounts.compactMap { $0.isRestricted ? nil : $0.quota?.effectiveClaudePercentage }
        guard !vals.isEmpty else { return 0 }
        return vals.reduce(0, +) / Double(vals.count)
    }

    public var primaryActiveAccount: Account? {
        if let appId = hostStatuses.first(where: { $0.host == .app })?.matchedAccountId,
           let acc = accounts.first(where: { $0.id == appId }) {
            return acc
        }
        if let anyId = hostStatuses.compactMap(\.matchedAccountId).first,
           let acc = accounts.first(where: { $0.id == anyId }) {
            return acc
        }
        return accounts.first
    }
}

/// 中央协调器：统一驱动账号存储、OAuth 登录、双池配额轮询、四宿主切换、指纹管理与本地遥测，
/// 并通过轻量化回调向 UIKit 界面与 MacBridge 菜单栏同步最新状态。
@MainActor
public final class ManagerCoordinator {
    public let storage: StorageManager
    public let oauthClient: OAuthClient
    public let quotaClient: QuotaClient
    public let switchEngine: SwitchEngine
    public let telemetryEngine: TelemetryEngine
    public let systemBridge: SystemBridgeProtocol

    public private(set) var accounts: [Account] = []
    public private(set) var hostStatuses: [HostActiveStatus] = []
    public private(set) var config: AppConfig
    public private(set) var todayTelemetry: TelemetrySnapshot = .empty(range: .today)
    public private(set) var isRefreshingAll: Bool = false
    public private(set) var lastRefreshDate: Date?
    public private(set) var statusMessage: String?

    private var observers: [UUID: (ManagerStateSnapshot) -> Void] = [:]
    private var pollingTask: Task<Void, Never>?

    public init(
        storage: StorageManager,
        systemBridge: SystemBridgeProtocol = NoOpSystemBridge(),
        oauthClient: OAuthClient = OAuthClient(),
        quotaClient: QuotaClient = QuotaClient(),
        telemetryEngine: TelemetryEngine = TelemetryEngine()
    ) {
        self.storage = storage
        self.systemBridge = systemBridge
        self.oauthClient = oauthClient
        self.quotaClient = quotaClient
        self.switchEngine = SwitchEngine(storage: storage, systemBridge: systemBridge)
        self.telemetryEngine = telemetryEngine
        self.config = storage.loadConfig()

        reloadLocalState()
    }

    // MARK: - Observation

    @discardableResult
    public func addObserver(_ handler: @escaping (ManagerStateSnapshot) -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        handler(currentSnapshot())
        return id
    }

    public func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    public func currentSnapshot() -> ManagerStateSnapshot {
        let activeIds = Set(hostStatuses.compactMap(\.matchedAccountId))
        let rec = SmartPickEngine.pickBest(
            from: accounts,
            filter: AccountSelectionFilter(
                strategy: config.defaultStrategy,
                preferPool: config.defaultPoolPreference,
                healthyOnly: true,
                excludeAccountIds: accounts.count > 1 ? activeIds : []
            )
        ) ?? SmartPickEngine.pickBest(
            from: accounts,
            filter: AccountSelectionFilter(
                strategy: config.defaultStrategy,
                preferPool: config.defaultPoolPreference,
                healthyOnly: true
            )
        )

        return ManagerStateSnapshot(
            accounts: accounts,
            hostStatuses: hostStatuses,
            config: config,
            recommendation: rec,
            todayTelemetry: todayTelemetry,
            isRefreshingAll: isRefreshingAll,
            lastRefreshDate: lastRefreshDate,
            statusMessage: statusMessage
        )
    }

    private func notifyObservers() {
        let snap = currentSnapshot()
        for handler in observers.values {
            handler(snap)
        }
    }

    // MARK: - Lifecycle & Polling

    public func startBackgroundServices() {
        refreshTelemetryAsync(range: .today)
        restartPollingTimer()
        if config.startupRefresh && !accounts.isEmpty {
            Task { await refreshAllQuotas() }
        }
    }

    public func stopBackgroundServices() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    private func restartPollingTimer() {
        pollingTask?.cancel()
        guard config.quotaPollingEnabled else { return }
        let minutes = max(1, config.quotaPollingIntervalMinutes)
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                if !self.accounts.isEmpty {
                    await self.refreshAllQuotas()
                }
                self.refreshTelemetryAsync(range: .today)
            }
        }
    }

    public func reloadLocalState() {
        accounts = storage.listAccounts()
        hostStatuses = switchEngine.detectActiveHosts(accounts: accounts, config: config)
        notifyObservers()
    }

    public func reloadLocalStateAsync() async {
        let loadedAccounts = storage.listAccounts()
        let engine = switchEngine
        let cfg = config
        let detectedHosts = await Task.detached(priority: .utility) {
            engine.detectActiveHosts(accounts: loadedAccounts, config: cfg)
        }.value
        accounts = loadedAccounts
        hostStatuses = detectedHosts
        notifyObservers()
    }

    // MARK: - Config

    public func updateConfig(_ mutate: (inout AppConfig) -> Void) throws {
        var next = config
        mutate(&next)
        try storage.saveConfig(next)
        config = next
        restartPollingTimer()
        notifyObservers()
    }

    // MARK: - Account Management & OAuth

    public func addAccountWithRefreshToken(
        refreshToken: String,
        profile: OAuthClientProfile = .standard,
        tags: [String] = []
    ) async throws -> Account {
        let token = try await oauthClient.refreshAccessToken(refreshToken: refreshToken.trimmingCharacters(in: .whitespacesAndNewlines), profile: profile)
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
        case .transientError:
            quotaSummary = QuotaSummary(subscriptionTier: projectMeta.tier, rawTier: projectMeta.rawTier)
        }

        let cleanedTags = tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let newAccount = Account(
            email: userInfo.email,
            name: userInfo.displayName,
            priority: 50,
            token: token,
            deviceProfile: DeviceFingerprintManager.generateProfile(),
            quota: quotaSummary,
            tags: cleanedTags,
            disabled: disabled,
            disabledReason: disabledReason,
            disabledAt: disabled ? Int64(Date().timeIntervalSince1970) : nil
        )

        let saved = try storage.upsertAccountByEmail(newAccount)
        statusMessage = "已添加账号 \(saved.email)"
        reloadLocalState()
        return saved
    }

    public func updateAccount(_ account: Account) throws {
        try storage.saveAccount(account)
        reloadLocalState()
    }

    public func deleteAccounts(ids: [String]) throws {
        try storage.deleteAccounts(ids: ids)
        statusMessage = "已删除 \(ids.count) 个账号"
        reloadLocalState()
    }

    public func reorderAccounts(ids: [String]) throws {
        try storage.reorderAccounts(orderedIds: ids)
        reloadLocalState()
    }

    public func unblockAccount(id: String) throws {
        var acc = try storage.loadAccount(id: id)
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
        try storage.saveAccount(acc)
        statusMessage = "已解除 \(acc.email) 的锁定状态"
        reloadLocalState()
    }

    public func setAccountDisabled(id: String, disabled: Bool, reason: String? = nil) throws {
        var acc = try storage.loadAccount(id: id)
        acc.disabled = disabled
        acc.disabledReason = disabled ? (reason ?? "手动禁用") : nil
        acc.disabledAt = disabled ? Int64(Date().timeIntervalSince1970) : nil
        try storage.saveAccount(acc)
        statusMessage = disabled ? "已禁用 \(acc.email)" : "已启用 \(acc.email)"
        reloadLocalState()
    }

    // MARK: - Quota Refresh & Ban Probe

    public func refreshQuota(accountId: String, notify: Bool = true) async throws -> Account {
        var acc = try storage.loadAccount(id: accountId)
        let profile = OAuthClientProfile.from(key: acc.token.oauthClientKey)

        if acc.token.isExpiredOrExpiringSoon {
            let refreshed = try await oauthClient.refreshAccessToken(refreshToken: acc.token.refreshToken, profile: profile)
            acc.token.accessToken = refreshed.accessToken
            acc.token.expiresIn = refreshed.expiresIn
            acc.token.expiryTimestamp = refreshed.expiryTimestamp
            if let idt = refreshed.idToken { acc.token.idToken = idt }
        }

        let meta = await quotaClient.fetchProjectAndTier(accessToken: acc.token.accessToken)
        if let pid = meta.projectId { acc.token.projectId = pid }

        let result = await quotaClient.fetchQuotaSafe(accessToken: acc.token.accessToken, projectId: acc.token.projectId)
        switch result {
        case .success(var summary):
            if summary.subscriptionTier == nil { summary.subscriptionTier = meta.tier ?? acc.quota?.subscriptionTier }
            if summary.rawTier == nil { summary.rawTier = meta.rawTier ?? acc.quota?.rawTier }
            acc.quota = summary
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
            if notify {
                statusMessage = "\(acc.email) 配额刷新暂不可用: \(msg)"
            }
        }

        try storage.saveAccount(acc)
        lastRefreshDate = Date()
        if notify {
            await reloadLocalStateAsync()
        }
        return acc
    }

    public func refreshAllQuotas() async {
        guard !isRefreshingAll else { return }
        isRefreshingAll = true
        notifyObservers()

        let targetIds = accounts.map(\.id)
        let concurrency = max(1, min(config.refreshConcurrency, 8))
        var successCount = 0

        await withTaskGroup(of: Bool.self) { group in
            var active = 0
            for id in targetIds {
                if active >= concurrency {
                    if let ok = await group.next(), ok { successCount += 1 }
                    active -= 1
                }
                active += 1
                group.addTask { [weak self] in
                    guard let self else { return false }
                    do {
                        _ = try await self.refreshQuota(accountId: id, notify: false)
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

        isRefreshingAll = false
        lastRefreshDate = Date()
        statusMessage = "配额刷新完成（\(successCount)/\(targetIds.count)）"
        await reloadLocalStateAsync()
    }

    public func probeBan(accountId: String) async throws -> BanProbeOutcome {
        var acc = try storage.loadAccount(id: accountId)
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
            statusMessage = "\(acc.email) 检测到上游封禁（\(info.code)）"
        case .notBanned:
            acc.banned = false
            acc.bannedCode = nil
            acc.bannedReason = nil
            acc.bannedAt = nil
            acc.banAppealUrl = nil
            statusMessage = "\(acc.email) 数据面探针正常，未被封禁"
        case .unknown:
            statusMessage = "\(acc.email) 探针返回不确定状态，保持原状"
        }

        try storage.saveAccount(acc)
        reloadLocalState()
        return outcome
    }

    // MARK: - Host Switching & Device Fingerprints

    public func switchAccount(id: String, target: TargetHost, forceRestart: Bool? = nil) async throws {
        var acc = try storage.loadAccount(id: id)
        if acc.token.isExpiredOrExpiringSoon {
            let profile = OAuthClientProfile.from(key: acc.token.oauthClientKey)
            if let refreshed = try? await oauthClient.refreshAccessToken(refreshToken: acc.token.refreshToken, profile: profile) {
                acc.token.accessToken = refreshed.accessToken
                acc.token.expiryTimestamp = refreshed.expiryTimestamp
                if let idt = refreshed.idToken { acc.token.idToken = idt }
                try? storage.saveAccount(acc)
            }
        }

        let shouldForce = forceRestart ?? config.forceRestartOnSwitch
        let engine = switchEngine
        let cfg = config
        try await Task.detached(priority: .userInitiated) {
            try engine.switchAccount(acc, target: target, forceRestart: shouldForce, config: cfg)
        }.value

        statusMessage = "已将 \(target.fullTitle) 切换至 \(acc.email)"
        await reloadLocalStateAsync()
    }

    public func smartSwitch(target: TargetHost = .all) async throws -> Account {
        let snap = currentSnapshot()
        guard let rec = snap.recommendation else {
            throw StorageError.accountNotFound("没有可用的健康账号可供智能切换")
        }
        try await switchAccount(id: rec.account.id, target: target)
        return rec.account
    }

    public func bindNewDeviceProfile(accountId: String, profile: DeviceProfile, label: String = "Generated") throws -> [DeviceProfileSnapshot] {
        var acc = try storage.loadAccount(id: accountId)
        let history = try DeviceFingerprintManager.bindProfile(profile, label: label, to: &acc, storage: storage)
        statusMessage = "已为 \(acc.email) 绑定独立设备指纹"
        reloadLocalState()
        return history
    }

    public func restoreOriginalHostDevice(for host: TargetHost) throws {
        guard let original = storage.loadOriginalDeviceProfile() else {
            throw StorageError.accountNotFound("尚未记录原始主机设备指纹")
        }
        guard let dir = switchEngine.resolveStorageDirectory(for: host, config: config) else {
            throw SwitchError.hostStorageNotFound(host.fullTitle)
        }
        try DeviceFingerprintManager.writeProfile(original, toStorageJSON: dir.appendingPathComponent("storage.json"), storage: storage)
        statusMessage = "已为 \(host.fullTitle) 恢复原始主机指纹"
        notifyObservers()
    }

    // MARK: - Telemetry & Diagnostics

    public func fetchTelemetry(range: TelemetryRange) async -> TelemetrySnapshot {
        let engine = telemetryEngine
        let snapshot = await Task.detached(priority: .utility) {
            engine.loadSnapshot(range: range)
        }.value
        if range == .today {
            todayTelemetry = snapshot
            notifyObservers()
        }
        return snapshot
    }

    public func refreshTelemetryAsync(range: TelemetryRange) {
        Task { _ = await fetchTelemetry(range: range) }
    }

    public func runDiagnostics() -> [DiagnosticCheckItem] {
        switchEngine.runDiagnostics(config: config, fingerprint: quotaClient.fingerprint)
    }

    // MARK: - Backup Import / Export

    public func exportBackup() throws -> Data {
        try storage.exportBackupData()
    }

    public func importBackup(data: Data, overwriteExisting: Bool = true) throws -> Int {
        let count = try storage.importBackupData(data, overwriteExisting: overwriteExisting)
        statusMessage = "已导入 \(count) 个账号"
        reloadLocalState()
        return count
    }
}
