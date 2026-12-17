import AntigravityDomain
import AntigravityInfra
import Foundation
import Security

public enum SwitchError: LocalizedError, Sendable {
    case hostStorageNotFound(String)
    case keychainWriteFailed(String)
    case databaseInjectionFailed(String)
    case noHealthyAccountAvailable
    case accountRestricted(email: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .hostStorageNotFound(let host): return "未检测到 \(host) 的本地配置目录"
        case .keychainWriteFailed(let msg): return "写入 macOS Keychain 失败: \(msg)"
        case .databaseInjectionFailed(let msg): return "写入 state.vscdb 失败: \(msg)"
        case .noHealthyAccountAvailable: return "没有可用的健康账号可供智能切换"
        case .accountRestricted(let email, let reason): return "账号 \(email) 无法切换：\(reason)"
        }
    }
}

/// Timing parameters for desktop host hot-switch and clean restart lifecycles.
/// Production defaults account for Antigravity 2.x's 2000ms `RESTART_COOLDOWN_MS`
/// on `language_server` respawn and Electron `before-quit` teardown delays.
public struct SwitchTimingConfiguration: Sendable, Equatable {
    public var pollIntervalMs: UInt64
    public var languageServerExitTimeoutMs: UInt64
    public var languageServerForceKillAfterMs: UInt64
    public var languageServerRespawnTimeoutMs: UInt64
    public var gracefulQuitTimeoutMs: UInt64
    public var forceKillWaitTimeoutMs: UInt64
    public var postExitSettleMs: UInt64
    public var launchVerifyTimeoutMs: UInt64
    public var launchRetryDelayMs: UInt64

    public static let `default` = SwitchTimingConfiguration(
        pollIntervalMs: 100,
        languageServerExitTimeoutMs: 2000,
        languageServerForceKillAfterMs: 1400,
        languageServerRespawnTimeoutMs: 6000,
        gracefulQuitTimeoutMs: 3500,
        forceKillWaitTimeoutMs: 3000,
        postExitSettleMs: 300,
        launchVerifyTimeoutMs: 3000,
        launchRetryDelayMs: 350
    )

    public init(
        pollIntervalMs: UInt64 = 100,
        languageServerExitTimeoutMs: UInt64 = 2000,
        languageServerForceKillAfterMs: UInt64 = 1400,
        languageServerRespawnTimeoutMs: UInt64 = 6000,
        gracefulQuitTimeoutMs: UInt64 = 3500,
        forceKillWaitTimeoutMs: UInt64 = 3000,
        postExitSettleMs: UInt64 = 300,
        launchVerifyTimeoutMs: UInt64 = 3000,
        launchRetryDelayMs: UInt64 = 350
    ) {
        self.pollIntervalMs = max(1, pollIntervalMs)
        self.languageServerExitTimeoutMs = languageServerExitTimeoutMs
        self.languageServerForceKillAfterMs = languageServerForceKillAfterMs
        self.languageServerRespawnTimeoutMs = languageServerRespawnTimeoutMs
        self.gracefulQuitTimeoutMs = gracefulQuitTimeoutMs
        self.forceKillWaitTimeoutMs = forceKillWaitTimeoutMs
        self.postExitSettleMs = postExitSettleMs
        self.launchVerifyTimeoutMs = launchVerifyTimeoutMs
        self.launchRetryDelayMs = launchRetryDelayMs
    }
}

/// 零代理四宿主无感热切服务（actor 隔离，异步无阻塞等待，杜绝并发切号竞态）。
public actor HostSwitchService {
    public let store: AccountStore
    public let system: SystemEnvironmentProtocol
    public let oauthClient: OAuthClient
    public let quotaClient: QuotaClient?
    private let homeDir: URL
    private let timing: SwitchTimingConfiguration

    public init(
        store: AccountStore,
        system: SystemEnvironmentProtocol = MacOSSystemEnvironment(),
        oauthClient: OAuthClient = OAuthClient(),
        quotaClient: QuotaClient? = nil,
        homeDirectory: URL = UserEnvironment.homeDirectoryURL,
        timing: SwitchTimingConfiguration = .default
    ) {
        self.store = store
        self.system = system
        self.oauthClient = oauthClient
        self.quotaClient = quotaClient
        self.homeDir = homeDirectory
        self.timing = timing
    }

    // MARK: - Host Path Resolution

    public nonisolated func resolveStorageDirectory(for host: TargetHost, config: AppConfig) -> URL? {
        let fm = FileManager.default
        let appSupport = homeDir.appendingPathComponent("Library/Application Support", isDirectory: true)
        switch host {
        case .app:
            if let custom = config.customPaths.appStorageDir?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return URL(fileURLWithPath: custom, isDirectory: true)
            }
            let candidates = ["Antigravity", "antigravity"].map {
                appSupport.appendingPathComponent("\($0)/User/globalStorage", isDirectory: true)
            }
            return candidates.first(where: { fm.fileExists(atPath: $0.appendingPathComponent("state.vscdb").path) })
                ?? candidates.first(where: { fm.fileExists(atPath: $0.path) })
                ?? candidates.first

        case .ide:
            if let custom = config.customPaths.ideStorageDir?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return URL(fileURLWithPath: custom, isDirectory: true)
            }
            let candidates = ["Antigravity IDE", "antigravity-ide", "antigravity_ide", "AntigravityIDE"].map {
                appSupport.appendingPathComponent("\($0)/User/globalStorage", isDirectory: true)
            }
            return candidates.first(where: { fm.fileExists(atPath: $0.appendingPathComponent("state.vscdb").path) })
                ?? candidates.first(where: { fm.fileExists(atPath: $0.path) })
                ?? candidates.first

        case .plugin:
            if let custom = config.customPaths.acpDir?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return URL(fileURLWithPath: custom, isDirectory: true)
            }
            return homeDir.appendingPathComponent(".gemini/antigravity-acp", isDirectory: true)

        case .agy:
            return homeDir.appendingPathComponent(".gemini", isDirectory: true)

        case .all:
            return nil
        }
    }

    // MARK: - Unified Switching

    public func switchAccount(
        id: String,
        target: TargetHost,
        forceRestart: Bool? = nil,
        verifyHealth: Bool = true
    ) async throws -> Account {
        var acc = try await store.loadAccount(id: id)
        let now = Int64(Date().timeIntervalSince1970)

        if acc.isRestricted {
            throw SwitchError.accountRestricted(
                email: acc.email,
                reason: acc.restrictionReason ?? "账号已封禁或受限"
            )
        }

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
                try? await store.saveAccount(acc)
            } catch let OAuthError.httpError(status, body) where OAuthClient.isPermanentRevocationError(status: status, body: body) {
                acc.disabled = true
                acc.disabledReason = "OAuth 凭据已失效或被撤销 (HTTP \(status))"
                acc.disabledAt = acc.disabledAt ?? now
                try? await store.saveAccount(acc)
                throw SwitchError.accountRestricted(
                    email: acc.email,
                    reason: acc.restrictionReason ?? "OAuth 凭据已失效"
                )
            } catch {
                // Transient network error while refreshing token: proceed with existing token if non-empty.
            }
        }

        // Pre-switch data-plane ban guard: if account hasn't been ban-checked within 10 minutes,
        // probe before mutating host credentials so banned accounts are blocked immediately.
        if verifyHealth, let quotaClient, !acc.token.accessToken.isEmpty {
            let needsPreSwitchProbe = acc.banCheckedAt == nil || (now - (acc.banCheckedAt ?? 0)) > 600
            if needsPreSwitchProbe {
                let models = acc.quota?.models.map(\.name) ?? []
                var outcome = await quotaClient.probeAccountBan(
                    accessToken: acc.token.accessToken,
                    projectId: acc.token.projectId,
                    availableModels: models,
                    timeout: 6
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
                        didRefreshToken = true
                        outcome = await quotaClient.probeAccountBan(
                            accessToken: acc.token.accessToken,
                            projectId: acc.token.projectId,
                            availableModels: models,
                            timeout: 6
                        )
                    } catch let OAuthError.httpError(status, body) where OAuthClient.isPermanentRevocationError(status: status, body: body) {
                        acc.disabled = true
                        acc.disabledReason = "OAuth 凭据已失效或被撤销 (HTTP \(status))"
                        acc.disabledAt = acc.disabledAt ?? now
                        try? await store.saveAccount(acc)
                        throw SwitchError.accountRestricted(
                            email: acc.email,
                            reason: acc.restrictionReason ?? "OAuth 凭据已失效"
                        )
                    } catch {
                        outcome = .unknown
                    }
                }

                if outcome == .unauthorized {
                    acc.disabled = true
                    acc.disabledReason = "Token 已过期或被撤销 (401)"
                    acc.disabledAt = acc.disabledAt ?? now
                    try? await store.saveAccount(acc)
                    throw SwitchError.accountRestricted(
                        email: acc.email,
                        reason: acc.restrictionReason ?? "Token 已失效 (401)"
                    )
                }

                if outcome != .unknown {
                    QuotaService.applyBanProbeOutcome(outcome, to: &acc, now: now)
                    try? await store.saveAccount(acc)
                    if acc.isRestricted {
                        throw SwitchError.accountRestricted(
                            email: acc.email,
                            reason: acc.restrictionReason ?? "账号已被上游封禁或受限"
                        )
                    }
                }
            }
        }

        let config = await store.loadConfig()
        let shouldForce = forceRestart ?? config.forceRestartOnSwitch
        try await executeSwitch(account: acc, target: target, forceRestart: shouldForce, config: config)

        try await store.recordActiveAccount(id: acc.id, for: target)
        acc.lastUsed = Int64(Date().timeIntervalSince1970)
        try? await store.saveAccount(acc)
        return acc
    }

    public func restoreOriginalHostDevice(for host: TargetHost) async throws {
        guard let original = await store.loadOriginalDeviceProfile() else {
            throw StorageError.accountNotFound("尚未记录原始主机设备指纹")
        }
        let config = await store.loadConfig()
        guard let dir = resolveStorageDirectory(for: host, config: config) else {
            throw SwitchError.hostStorageNotFound(host.fullTitle)
        }
        let storageJSON = dir.appendingPathComponent("storage.json")
        let existing = try? Data(contentsOf: storageJSON)
        let merged = try DeviceFingerprintGenerator.mergeProfile(original, intoStorageJSONData: existing)
        try AccountStore.atomicWriteSecure(merged, to: storageJSON)
    }

    // MARK: - Internal Switch Implementation

    private func executeSwitch(account: Account, target: TargetHost, forceRestart: Bool, config: AppConfig) async throws {
        switch target {
        case .app:
            try await switchDesktopHost(account: account, host: .app, appName: "Antigravity", forceRestart: forceRestart, config: config)
        case .ide:
            try await switchDesktopHost(account: account, host: .ide, appName: "Antigravity IDE", forceRestart: forceRestart, config: config)
        case .plugin:
            try await switchAcpPlugin(account: account, config: config)
        case .agy:
            try await switchCliAgy(account: account)
        case .all:
            var errors: [Error] = []
            for host in TargetHost.individualHosts {
                do {
                    try await executeSwitch(account: account, target: host, forceRestart: forceRestart, config: config)
                } catch {
                    errors.append(error)
                }
            }
            if errors.count == TargetHost.individualHosts.count, let first = errors.first {
                throw first
            }
        }
    }

    private func switchDesktopHost(
        account: Account,
        host: TargetHost,
        appName: String,
        forceRestart: Bool,
        config: AppConfig
    ) async throws {
        guard let storageDir = resolveStorageDirectory(for: host, config: config) else {
            throw SwitchError.hostStorageNotFound(appName)
        }

        let bundleId = host == .app ? "com.google.antigravity" : nil
        let appPattern = host == .ide ? "Antigravity IDE\\.app/" : "Antigravity\\.app/"
        let mainProcessPattern = host == .ide
            ? "Antigravity IDE\\.app/Contents/MacOS/"
            : "Antigravity\\.app/Contents/MacOS/"
        let lsPattern = host == .ide
            ? "Antigravity IDE\\.app/.*language_server"
            : "Antigravity\\.app/.*language_server"

        let initialPIDs = await system.findProcessPIDs(matchingPattern: appPattern)
        let isWorkspaceRunning = await system.isApplicationRunning(appName: appName, bundleIdentifier: bundleId)
        let isRunning = !initialPIDs.isEmpty || isWorkspaceRunning

        if isRunning && !forceRestart {
            try await applyAllDesktopCredentials(host: host, storageDir: storageDir, account: account)

            let killedPIDs = await system.findProcessPIDs(matchingPattern: lsPattern)
            if !killedPIDs.isEmpty {
                let killedSet = Set(killedPIDs)
                await system.terminateProcesses(pids: killedPIDs, force: false)

                // Wait until the old language_server actually exits (escalating to SIGKILL if stubborn)
                // so credentials written next cannot be overwritten by an exit flush.
                await waitForPIDsToExit(
                    killedSet,
                    pattern: lsPattern,
                    timeoutMs: timing.languageServerExitTimeoutMs,
                    forceKillAfterMs: timing.languageServerForceKillAfterMs
                )

                // Re-apply only if exiting language_server clobbered the Keychain slot or slot is unreadable.
                if await shouldReapplyAfterExit(host: host, account: account) {
                    try await applyAllDesktopCredentials(host: host, storageDir: storageDir, account: account)
                }

                // Poll past Antigravity 2.x's 2000ms RESTART_COOLDOWN_MS + startup latency.
                let respawned = await waitForLanguageServerRespawn(
                    excluding: killedSet,
                    lsPattern: lsPattern,
                    appPattern: appPattern,
                    appName: appName,
                    bundleIdentifier: bundleId,
                    timeoutMs: timing.languageServerRespawnTimeoutMs
                )
                if respawned {
                    return
                }
            }

            // Fallback to a clean, verified full restart if language_server did not respawn
            // (e.g. host hit MAX_RESTARTS=3 within 60s or language_server wasn't present).
            try await performCleanDesktopRestart(
                account: account,
                host: host,
                storageDir: storageDir,
                appName: appName,
                bundleIdentifier: bundleId,
                appPattern: appPattern,
                mainProcessPattern: mainProcessPattern
            )
        } else if isRunning && forceRestart {
            try await performCleanDesktopRestart(
                account: account,
                host: host,
                storageDir: storageDir,
                appName: appName,
                bundleIdentifier: bundleId,
                appPattern: appPattern,
                mainProcessPattern: mainProcessPattern
            )
        } else {
            try await applyAllDesktopCredentials(host: host, storageDir: storageDir, account: account)
            if await system.installedApplicationURL(named: appName, bundleIdentifier: bundleId) != nil {
                _ = await launchAndVerifyApplication(
                    appName: appName,
                    bundleIdentifier: bundleId,
                    appPattern: appPattern
                )
            }
        }
    }

    private func shouldReapplyAfterExit(host: TargetHost, account: Account) async -> Bool {
        guard host == .app else { return true }
        guard let slot = await readActiveKeychainSlot() else { return true }
        let expectedUnified = Self.accountUsesUnifiedSlot(account)
        let emailMatches = slot.email?.caseInsensitiveCompare(account.email) == .orderedSame
        return !emailMatches || slot.unified != expectedUnified
    }

    private func applyAllDesktopCredentials(host: TargetHost, storageDir: URL, account: Account) async throws {
        try await applyHostCredentials(storageDir: storageDir, account: account)
        let shouldWriteKeychain = host == .app
            || !FileManager.default.fileExists(atPath: storageDir.appendingPathComponent("state.vscdb").path)
        if shouldWriteKeychain {
            try await writeSystemKeychain(account: account)
            try writeCliFileCredentials(account: account)
        }
    }

    /// Terminates a desktop Electron host cleanly (NSRunningApplication.terminate first,
    /// escalating to forceTerminate + SIGKILL only if it does not exit in time), waits
    /// until zero host processes remain so LaunchServices and Electron's SingletonLock
    /// are completely released, re-injects credentials with zero lock contention, and
    /// relaunches with startup verification.
    private func performCleanDesktopRestart(
        account: Account,
        host: TargetHost,
        storageDir: URL,
        appName: String,
        bundleIdentifier: String?,
        appPattern: String,
        mainProcessPattern: String
    ) async throws {
        let askedGracefully = await system.requestGracefulQuit(appName: appName, bundleIdentifier: bundleIdentifier)
        if !askedGracefully {
            let mainPIDs = await system.findProcessPIDs(matchingPattern: mainProcessPattern)
            if !mainPIDs.isEmpty {
                await system.terminateProcesses(pids: mainPIDs, force: false)
            } else {
                let fallbackPIDs = await system.findProcessPIDs(matchingPattern: appPattern)
                if !fallbackPIDs.isEmpty {
                    await system.terminateProcesses(pids: fallbackPIDs, force: false)
                }
            }
        }

        let exitedGracefully = await waitForAllHostProcessesToExit(
            appName: appName,
            bundleIdentifier: bundleIdentifier,
            appPattern: appPattern,
            timeoutMs: timing.gracefulQuitTimeoutMs
        )

        if !exitedGracefully {
            await system.forceTerminateApplication(appName: appName, bundleIdentifier: bundleIdentifier)
            let stubbornPIDs = await system.findProcessPIDs(matchingPattern: appPattern)
            if !stubbornPIDs.isEmpty {
                await system.terminateProcesses(pids: stubbornPIDs, force: true)
            }

            let exitedAfterForce = await waitForAllHostProcessesToExit(
                appName: appName,
                bundleIdentifier: bundleIdentifier,
                appPattern: appPattern,
                timeoutMs: timing.forceKillWaitTimeoutMs,
                reapStragglersWithForceKill: true
            )
            if !exitedAfterForce {
                let stragglers = await system.findProcessPIDs(matchingPattern: appPattern)
                if !stragglers.isEmpty {
                    await system.terminateProcesses(pids: stragglers, force: true)
                }
            }
        }

        // Allow LaunchServices registration & Electron SingletonLock descriptors to clear.
        if timing.postExitSettleMs > 0 {
            try? await Task.sleep(for: .milliseconds(timing.postExitSettleMs))
        }

        try await applyAllDesktopCredentials(host: host, storageDir: storageDir, account: account)

        _ = await launchAndVerifyApplication(
            appName: appName,
            bundleIdentifier: bundleIdentifier,
            appPattern: appPattern
        )
    }

    private func waitForPIDsToExit(
        _ targetPIDs: Set<Int32>,
        pattern: String,
        timeoutMs: UInt64,
        forceKillAfterMs: UInt64
    ) async {
        let step = timing.pollIntervalMs
        var elapsed: UInt64 = 0
        var escalated = false

        while elapsed < timeoutMs {
            let current = await system.findProcessPIDs(matchingPattern: pattern)
            let remaining = current.filter { targetPIDs.contains($0) }
            if remaining.isEmpty {
                return
            }
            if !escalated && elapsed >= forceKillAfterMs {
                escalated = true
                await system.terminateProcesses(pids: remaining, force: true)
            }
            try? await Task.sleep(for: .milliseconds(step))
            elapsed += step
        }

        let remaining = (await system.findProcessPIDs(matchingPattern: pattern)).filter { targetPIDs.contains($0) }
        if !remaining.isEmpty {
            await system.terminateProcesses(pids: remaining, force: true)
        }
    }

    private func waitForLanguageServerRespawn(
        excluding killedSet: Set<Int32>,
        lsPattern: String,
        appPattern: String,
        appName: String,
        bundleIdentifier: String?,
        timeoutMs: UInt64
    ) async -> Bool {
        let step = timing.pollIntervalMs
        var elapsed: UInt64 = 0

        while elapsed < timeoutMs {
            let currentLS = await system.findProcessPIDs(matchingPattern: lsPattern)
            if currentLS.contains(where: { !killedSet.contains($0) }) {
                return true
            }

            let appPIDs = await system.findProcessPIDs(matchingPattern: appPattern)
            let workspaceRunning = await system.isApplicationRunning(appName: appName, bundleIdentifier: bundleIdentifier)
            if appPIDs.isEmpty && !workspaceRunning {
                return false
            }

            try? await Task.sleep(for: .milliseconds(step))
            elapsed += step
        }
        return false
    }

    private func waitForAllHostProcessesToExit(
        appName: String,
        bundleIdentifier: String?,
        appPattern: String,
        timeoutMs: UInt64,
        reapStragglersWithForceKill: Bool = false
    ) async -> Bool {
        let step = timing.pollIntervalMs
        var elapsed: UInt64 = 0

        while elapsed < timeoutMs {
            let pids = await system.findProcessPIDs(matchingPattern: appPattern)
            let running = await system.isApplicationRunning(appName: appName, bundleIdentifier: bundleIdentifier)
            if pids.isEmpty && !running {
                return true
            }
            if reapStragglersWithForceKill && elapsed > 0 && elapsed % (step * 4) == 0 {
                if running {
                    await system.forceTerminateApplication(appName: appName, bundleIdentifier: bundleIdentifier)
                }
                if !pids.isEmpty {
                    await system.terminateProcesses(pids: pids, force: true)
                }
            }
            try? await Task.sleep(for: .milliseconds(step))
            elapsed += step
        }

        let finalPIDs = await system.findProcessPIDs(matchingPattern: appPattern)
        let finalRunning = await system.isApplicationRunning(appName: appName, bundleIdentifier: bundleIdentifier)
        return finalPIDs.isEmpty && !finalRunning
    }

    private func launchAndVerifyApplication(
        appName: String,
        bundleIdentifier: String?,
        appPattern: String
    ) async -> Bool {
        for attempt in 0..<2 {
            _ = await system.launchApplication(named: appName)

            let step = timing.pollIntervalMs
            var elapsed: UInt64 = 0
            while elapsed < timing.launchVerifyTimeoutMs {
                let running = await system.isApplicationRunning(appName: appName, bundleIdentifier: bundleIdentifier)
                let pids = await system.findProcessPIDs(matchingPattern: appPattern)
                if running || !pids.isEmpty {
                    return true
                }
                try? await Task.sleep(for: .milliseconds(step))
                elapsed += step
            }

            if attempt == 0 && timing.launchRetryDelayMs > 0 {
                try? await Task.sleep(for: .milliseconds(timing.launchRetryDelayMs))
            }
        }
        return false
    }

    private func applyHostCredentials(storageDir: URL, account: Account) async throws {
        let fm = FileManager.default
        let storageJSON = storageDir.appendingPathComponent("storage.json")
        if let existingData = try? Data(contentsOf: storageJSON),
           let currentDevice = DeviceFingerprintGenerator.decodeProfile(fromStorageJSONData: existingData) {
            try? await store.saveOriginalDeviceProfileIfNeeded(currentDevice)
        }
        if let profile = account.deviceProfile, fm.fileExists(atPath: storageDir.path) {
            let existing = try? Data(contentsOf: storageJSON)
            if let merged = try? DeviceFingerprintGenerator.mergeProfile(profile, intoStorageJSONData: existing) {
                try? AccountStore.atomicWriteSecure(merged, to: storageJSON)
            }
        }

        let dbPath = storageDir.appendingPathComponent("state.vscdb")
        if fm.fileExists(atPath: dbPath.path) {
            try SQLiteStateInjector.injectSQLiteState(dbPath: dbPath, account: account)
        }
    }

    private func switchAcpPlugin(account: Account, config: AppConfig) async throws {
        guard let acpDir = resolveStorageDirectory(for: .plugin, config: config) else {
            throw SwitchError.hostStorageNotFound("ACP Plugin")
        }

        let profile = OAuthClientProfile.from(key: account.token.oauthClientKey)
        let tokenPayload: [String: Any] = [
            "client_id": profile.clientId,
            "client_secret": profile.clientSecret,
            "refresh_token": account.token.refreshToken,
            "token_uri": OAuthClient.tokenURL,
            "scopes": [
                "https://www.googleapis.com/auth/cloud-platform",
                "https://www.googleapis.com/auth/userinfo.email",
                "https://www.googleapis.com/auth/aicode"
            ],
            "project_id": account.token.projectId ?? ""
        ]
        let tokenData = try JSONSerialization.data(withJSONObject: tokenPayload, options: [.sortedKeys])
        try AccountStore.atomicWriteSecure(tokenData, to: acpDir.appendingPathComponent("acp_token.json"))

        let settingsURL = acpDir.appendingPathComponent("settings.json")
        var settings: [String: Any] = [:]
        if let existing = try? Data(contentsOf: settingsURL),
           let parsed = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            settings = parsed
        }
        var auth = (settings["auth"] as? [String: Any]) ?? [:]
        auth["type"] = "oauth-personal"
        settings["auth"] = auth
        let settingsData = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys])
        try AccountStore.atomicWriteSecure(settingsData, to: settingsURL)

        if let tokenStr = String(data: tokenData, encoding: .utf8) {
            _ = await system.writeKeychainGenericPassword(service: "gemini", accountName: "antigravity-acp", secret: tokenStr)
        }

        let pids = await system.findProcessPIDs(matchingPattern: "agy_acp_server")
        if !pids.isEmpty {
            await system.terminateProcesses(pids: pids, force: false)
        }
    }

    private func switchCliAgy(account: Account) async throws {
        try await writeSystemKeychain(account: account)
        try writeCliFileCredentials(account: account)
    }

    private struct KeychainSlotInfo: Sendable {
        let slotAccount: String
        let email: String?
        let unified: Bool
    }

    private static let keychainService = "gemini"
    private static let legacyKeychainAccount = "antigravity"
    private static let unifiedKeychainAccount = "antigravity-unified"
    private static let goKeyringBase64Prefix = "go-keyring-base64:"
    private static let goKeyringHexPrefix = "go-keyring-encoded:"

    private nonisolated var unifiedSessionFlagURL: URL {
        homeDir.appendingPathComponent(".gemini/antigravity-unified-session")
    }

    private nonisolated var cliUnifiedSessionFlagURL: URL {
        homeDir.appendingPathComponent(".gemini/antigravity-cli-unified-session")
    }

    private static func accountUsesUnifiedSlot(_ account: Account) -> Bool {
        OAuthClientProfile.from(key: account.token.oauthClientKey) == .enterpriseGcp || account.token.isGcpTos
    }

    private static func generateWriterId() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func decodeGoKeyringSecret(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix(goKeyringBase64Prefix) {
            let b64 = String(trimmed.dropFirst(goKeyringBase64Prefix.count))
            guard let data = Data(base64Encoded: b64) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        if trimmed.hasPrefix(goKeyringHexPrefix) {
            let hex = Array(trimmed.dropFirst(goKeyringHexPrefix.count).utf8)
            var out: [UInt8] = []
            var i = 0
            while i + 1 < hex.count {
                guard let b = UInt8(String(decoding: hex[i...i + 1], as: UTF8.self), radix: 16) else { return nil }
                out.append(b)
                i += 2
            }
            return String(decoding: out, as: UTF8.self)
        }
        return trimmed
    }

    private static func parseKeychainSlot(account: String, raw: String) -> KeychainSlotInfo? {
        guard let decoded = decodeGoKeyringSecret(raw),
              let data = decoded.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let email = (obj["id_token_email"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let validEmail = (email?.contains("@") == true) ? email : nil
        let unified = (obj["unified"] as? Bool) ?? (account == unifiedKeychainAccount)
        return KeychainSlotInfo(slotAccount: account, email: validEmail, unified: unified)
    }

    private func readActiveKeychainSlot() async -> KeychainSlotInfo? {
        let flagExists = FileManager.default.fileExists(atPath: unifiedSessionFlagURL.path)
        let primary = flagExists ? Self.unifiedKeychainAccount : Self.legacyKeychainAccount
        let fallback = flagExists ? Self.legacyKeychainAccount : Self.unifiedKeychainAccount

        if let raw = await system.readKeychainGenericPassword(service: Self.keychainService, accountName: primary),
           let parsed = Self.parseKeychainSlot(account: primary, raw: raw) {
            return parsed
        }
        if let raw = await system.readKeychainGenericPassword(service: Self.keychainService, accountName: fallback),
           let parsed = Self.parseKeychainSlot(account: fallback, raw: raw) {
            return parsed
        }
        return nil
    }

    private func writeCliFileCredentials(account: Account) throws {
        let geminiDir = homeDir.appendingPathComponent(".gemini", isDirectory: true)
        let expirySecs = account.token.expiryTimestamp > 10_000_000_000
            ? account.token.expiryTimestamp / 1000
            : (account.token.expiryTimestamp > 0 ? account.token.expiryTimestamp : Int64(Date().timeIntervalSince1970) + 3600)

        let oauthCreds: [String: Any] = [
            "access_token": account.token.accessToken,
            "refresh_token": account.token.refreshToken,
            "token_type": "Bearer",
            "expiry_date": expirySecs * 1000,
            "id_token": account.token.idToken ?? ""
        ]
        if let data = try? JSONSerialization.data(withJSONObject: oauthCreds, options: [.prettyPrinted, .sortedKeys]) {
            try AccountStore.atomicWriteSecure(data, to: geminiDir.appendingPathComponent("oauth_creds.json"))
        }

        let activeObj: [String: Any] = [
            "active": account.email,
            "old": []
        ]
        if let data = try? JSONSerialization.data(withJSONObject: activeObj, options: [.prettyPrinted, .sortedKeys]) {
            try AccountStore.atomicWriteSecure(data, to: geminiDir.appendingPathComponent("google_accounts.json"))
        }
    }

    private func writeSystemKeychain(account: Account) async throws {
        let now = Int64(Date().timeIntervalSince1970)
        let rawExpiry = account.token.expiryTimestamp > 0 ? account.token.expiryTimestamp : now + 3600
        let expirySecs = rawExpiry > 10_000_000_000 ? rawExpiry / 1000 : rawExpiry
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let expiryStr = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(expirySecs)))
        let expiresIn = max(60, expirySecs - now)
        let tokenType = account.token.tokenType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Bearer"
            : account.token.tokenType

        let isUnified = Self.accountUsesUnifiedSlot(account)
        var payload: [String: Any] = [
            "token": [
                "access_token": account.token.accessToken,
                "token_type": tokenType,
                "refresh_token": account.token.refreshToken,
                "expiry": expiryStr,
                "expires_in": expiresIn
            ],
            "auth_method": "consumer",
            "id_token_email": account.email,
            "writer_id": Self.generateWriterId()
        ]
        if isUnified {
            payload["unified"] = true
        }

        let jsonData: Data
        do {
            jsonData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        } catch {
            throw SwitchError.keychainWriteFailed("序列化槽位凭据失败: \(error.localizedDescription)")
        }

        let encoded = "\(Self.goKeyringBase64Prefix)\(jsonData.base64EncodedString())"
        let targetSlot = isUnified ? Self.unifiedKeychainAccount : Self.legacyKeychainAccount
        let staleSlot = isUnified ? Self.legacyKeychainAccount : Self.unifiedKeychainAccount

        let wrote = await system.writeKeychainGenericPassword(
            service: Self.keychainService,
            accountName: targetSlot,
            secret: encoded
        )
        guard wrote else {
            throw SwitchError.keychainWriteFailed("无法写入 Keychain 槽位 \(Self.keychainService)/\(targetSlot)")
        }

        let fm = FileManager.default
        if isUnified {
            try AccountStore.atomicWriteSecure(Data(), to: unifiedSessionFlagURL)
        } else {
            for flagURL in [unifiedSessionFlagURL, cliUnifiedSessionFlagURL] {
                if fm.fileExists(atPath: flagURL.path) {
                    try fm.removeItem(at: flagURL)
                }
            }
        }

        _ = await system.deleteKeychainGenericPassword(service: Self.keychainService, accountName: staleSlot)

        for fallback in [
            homeDir.appendingPathComponent(".gemini/jetski-standalone-oauth-token"),
            homeDir.appendingPathComponent(".gemini/jetski-standalone-oauth-token-unified")
        ] where fm.fileExists(atPath: fallback.path) {
            try? fm.removeItem(at: fallback)
        }
    }

    // MARK: - Host Active Account Detection & Doctor

    public func detectActiveHosts(accounts: [Account], config: AppConfig) async -> [HostActiveStatus] {
        let fm = FileManager.default
        let index = await store.loadIndex()
        let emailMap = Dictionary(accounts.map { ($0.email.lowercased(), $0.id) }, uniquingKeysWith: { first, _ in first })
        let idMap = Dictionary(accounts.map { ($0.id, $0.email) }, uniquingKeysWith: { first, _ in first })

        async let appPIDsRunning = !system.findProcessPIDs(matchingPattern: "Antigravity\\.app/").isEmpty
        async let appWorkspaceRunning = system.isApplicationRunning(appName: "Antigravity", bundleIdentifier: "com.google.antigravity")
        async let idePIDsRunning = !system.findProcessPIDs(matchingPattern: "Antigravity IDE\\.app/").isEmpty
        async let ideWorkspaceRunning = system.isApplicationRunning(appName: "Antigravity IDE", bundleIdentifier: nil)
        async let acpRunning = !system.findProcessPIDs(matchingPattern: "agy_acp_server").isEmpty
        async let agyRunning = !system.findProcessPIDs(matchingPattern: "(^|/)agy( |$)").isEmpty
        async let appInstalledURL = system.installedApplicationURL(named: "Antigravity", bundleIdentifier: "com.google.antigravity")
        async let ideInstalledURL = system.installedApplicationURL(named: "Antigravity IDE", bundleIdentifier: nil)
        async let activeKeychainSlot = readActiveKeychainSlot()

        let (appHasPIDs, appInWorkspace, ideHasPIDs, ideInWorkspace, isAcpRunning, isAgyRunning, resolvedAppURL, resolvedIdeURL, keychainSlot) = await (
            appPIDsRunning, appWorkspaceRunning, idePIDsRunning, ideWorkspaceRunning, acpRunning, agyRunning, appInstalledURL, ideInstalledURL, activeKeychainSlot
        )
        let keychainEmail = keychainSlot?.email
        let isAppRunning = appHasPIDs || appInWorkspace
        let isIdeRunning = ideHasPIDs || ideInWorkspace

        return TargetHost.individualHosts.map { host in
            let dir = resolveStorageDirectory(for: host, config: config)
            switch host {
            case .app:
                let appExists = resolvedAppURL != nil
                    || (dir.map { fm.fileExists(atPath: $0.appendingPathComponent("state.vscdb").path) } ?? false)
                let dbEmail = dir.flatMap { SQLiteStateInjector.readActiveEmail(fromSQLite: $0.appendingPathComponent("state.vscdb")) }
                let fallbackEmail = index.currentClassicAccountId.flatMap { idMap[$0] }
                let email = keychainEmail ?? dbEmail ?? fallbackEmail
                let matched = email != nil ? email.flatMap { emailMap[$0.lowercased()] } : index.currentClassicAccountId
                return HostActiveStatus(
                    host: .app,
                    installed: appExists,
                    running: isAppRunning,
                    activeEmail: email,
                    matchedAccountId: matched,
                    storagePath: dir?.path
                )

            case .ide:
                let ideExists = resolvedIdeURL != nil
                    || (dir.map { fm.fileExists(atPath: $0.appendingPathComponent("state.vscdb").path) } ?? false)
                let dbEmail = dir.flatMap { SQLiteStateInjector.readActiveEmail(fromSQLite: $0.appendingPathComponent("state.vscdb")) }
                let fallbackEmail = index.currentIdeAccountId.flatMap { idMap[$0] }
                let email = dbEmail ?? keychainEmail ?? fallbackEmail
                let matched = email != nil ? email.flatMap { emailMap[$0.lowercased()] } : index.currentIdeAccountId
                return HostActiveStatus(
                    host: .ide,
                    installed: ideExists,
                    running: isIdeRunning,
                    activeEmail: email,
                    matchedAccountId: matched,
                    storagePath: dir?.path
                )

            case .plugin:
                let tokenPath = dir?.appendingPathComponent("acp_token.json")
                let installed = tokenPath.map { fm.fileExists(atPath: $0.path) } ?? false
                let email = index.currentAcpAccountId.flatMap { idMap[$0] }
                return HostActiveStatus(
                    host: .plugin,
                    installed: installed,
                    running: isAcpRunning,
                    activeEmail: email,
                    matchedAccountId: index.currentAcpAccountId,
                    storagePath: dir?.path
                )

            case .agy:
                let activeFile = homeDir.appendingPathComponent(".gemini/google_accounts.json")
                var fileEmail: String?
                if let data = try? Data(contentsOf: activeFile),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let active = obj["active"] as? String, active.contains("@") {
                    fileEmail = active
                }
                let cliInstalled = fm.fileExists(atPath: activeFile.path)
                    || fm.fileExists(atPath: "/usr/local/bin/agy")
                    || fm.fileExists(atPath: "/opt/homebrew/bin/agy")
                    || fm.fileExists(atPath: homeDir.appendingPathComponent(".local/bin/agy").path)
                let email = keychainEmail ?? fileEmail ?? index.currentAgyAccountId.flatMap { idMap[$0] }
                let matched = email != nil ? email.flatMap { emailMap[$0.lowercased()] } : index.currentAgyAccountId
                return HostActiveStatus(
                    host: .agy,
                    installed: cliInstalled,
                    running: isAgyRunning,
                    activeEmail: email,
                    matchedAccountId: matched,
                    storagePath: dir?.path
                )

            case .all:
                return HostActiveStatus(host: .all, installed: false, running: false, activeEmail: nil, matchedAccountId: nil, storagePath: nil)
            }
        }
    }

    public func runDiagnostics(config: AppConfig, fingerprint: HubFingerprint) async -> [DiagnosticCheckItem] {
        let fm = FileManager.default
        var items: [DiagnosticCheckItem] = []

        let dataExists = fm.fileExists(atPath: store.baseURL.path)
        items.append(DiagnosticCheckItem(
            title: "独立数据目录",
            detail: "\(store.baseURL.path)（独立运行，不修改 ~/.antigravity_tools）",
            severity: dataExists ? .ok : .error
        ))

        items.append(DiagnosticCheckItem(
            title: "出站 Hub 指纹",
            detail: "v\(fingerprint.version) · CL \(fingerprint.changelist)（来源: \(fingerprint.source)）",
            severity: fingerprint.source == "local" ? .ok : .warning
        ))

        let accounts = await store.listAccounts()
        let hosts = await detectActiveHosts(accounts: accounts, config: config)
        for status in hosts {
            let detail: String
            if status.installed {
                let runLabel = status.running ? "运行中" : "未运行"
                let accLabel = status.activeEmail ?? "未绑定账号"
                detail = "\(runLabel) · 当前: \(accLabel) · 路径: \(status.storagePath ?? "-")"
            } else {
                detail = "未检测到安装或配置目录（\(status.storagePath ?? "-")）"
            }
            items.append(DiagnosticCheckItem(
                title: status.host.fullTitle,
                detail: detail,
                severity: status.installed ? .ok : .warning
            ))
        }

        let geminiDir = homeDir.appendingPathComponent(".gemini/antigravity", isDirectory: true)
        let hasTelemetry = fm.fileExists(atPath: geminiDir.appendingPathComponent("conversations").path)
            || fm.fileExists(atPath: geminiDir.appendingPathComponent("brain").path)
        items.append(DiagnosticCheckItem(
            title: "本地零代理遥测数据源",
            detail: hasTelemetry ? "已发现 \(geminiDir.path)（只读解析）" : "暂未发现本地会话记录目录",
            severity: hasTelemetry ? .ok : .warning
        ))

        return items
    }
}
