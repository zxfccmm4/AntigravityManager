import Foundation
import Security

public struct ProcessExecutionResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Abstracts macOS process & workspace operations so AntigravityCore stays compatible with
/// both Mac Catalyst (backed by MacBridge AppKit bundle) and unit tests (mocked).
public protocol SystemBridgeProtocol: AnyObject, Sendable {
    func runCommand(_ executable: String, arguments: [String], stdin: String?) -> ProcessExecutionResult
    func findProcessPIDs(matchingPattern pattern: String) -> [Int32]
    func terminateProcesses(pids: [Int32], force: Bool)
    func launchApplication(named appName: String) -> Bool
    func openFolderInFinder(_ path: String)
    func openURLInBrowser(_ url: URL)
}

public final class NoOpSystemBridge: SystemBridgeProtocol, @unchecked Sendable {
    public init() {}
    public func runCommand(_ executable: String, arguments: [String], stdin: String?) -> ProcessExecutionResult {
        ProcessExecutionResult(exitCode: 0, stdout: "", stderr: "")
    }
    public func findProcessPIDs(matchingPattern pattern: String) -> [Int32] { [] }
    public func terminateProcesses(pids: [Int32], force: Bool) {}
    public func launchApplication(named appName: String) -> Bool { false }
    public func openFolderInFinder(_ path: String) {}
    public func openURLInBrowser(_ url: URL) {}
}

public enum SwitchError: LocalizedError {
    case hostStorageNotFound(String)
    case keychainWriteFailed(String)
    case databaseInjectionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .hostStorageNotFound(let host): return "未检测到 \(host) 的本地配置目录"
        case .keychainWriteFailed(let msg): return "写入 macOS Keychain 失败: \(msg)"
        case .databaseInjectionFailed(let msg): return "写入 state.vscdb 失败: \(msg)"
        }
    }
}

/// 零代理四宿主无感热切引擎（App · IDE · ACP Plugin · agy CLI）。
public final class SwitchEngine: @unchecked Sendable {
    private let storage: StorageManager
    private let systemBridge: SystemBridgeProtocol
    private let homeDir: URL
    private let fileManager = FileManager.default

    public init(
        storage: StorageManager,
        systemBridge: SystemBridgeProtocol = NoOpSystemBridge(),
        homeDirectory: URL = UserEnvironment.homeDirectoryURL
    ) {
        self.storage = storage
        self.systemBridge = systemBridge
        self.homeDir = homeDirectory
    }

    // MARK: - Host Path Resolution

    public func resolveStorageDirectory(for host: TargetHost, config: AppConfig) -> URL? {
        let appSupport = homeDir.appendingPathComponent("Library/Application Support", isDirectory: true)
        switch host {
        case .app:
            if let custom = config.customPaths.appStorageDir?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return URL(fileURLWithPath: custom, isDirectory: true)
            }
            let candidates = ["Antigravity", "antigravity"].map {
                appSupport.appendingPathComponent("\($0)/User/globalStorage", isDirectory: true)
            }
            return candidates.first(where: { fileManager.fileExists(atPath: $0.appendingPathComponent("state.vscdb").path) })
                ?? candidates.first(where: { fileManager.fileExists(atPath: $0.path) })
                ?? candidates.first

        case .ide:
            if let custom = config.customPaths.ideStorageDir?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return URL(fileURLWithPath: custom, isDirectory: true)
            }
            let candidates = ["Antigravity IDE", "antigravity-ide", "antigravity_ide", "AntigravityIDE"].map {
                appSupport.appendingPathComponent("\($0)/User/globalStorage", isDirectory: true)
            }
            return candidates.first(where: { fileManager.fileExists(atPath: $0.appendingPathComponent("state.vscdb").path) })
                ?? candidates.first(where: { fileManager.fileExists(atPath: $0.path) })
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

    // MARK: - Unified Switching Entry Point

    public func switchAccount(_ account: Account, target: TargetHost, forceRestart: Bool, config: AppConfig) throws {
        switch target {
        case .app:
            try switchDesktopHost(account: account, host: .app, appName: "Antigravity", forceRestart: forceRestart, config: config)
        case .ide:
            try switchDesktopHost(account: account, host: .ide, appName: "Antigravity IDE", forceRestart: forceRestart, config: config)
        case .plugin:
            try switchAcpPlugin(account: account, config: config)
        case .agy:
            try switchCliAgy(account: account)
        case .all:
            // Best-effort across all 4 hosts, throwing only if every single host failed
            var errors: [Error] = []
            for host in TargetHost.individualHosts {
                do {
                    try switchAccount(account, target: host, forceRestart: forceRestart, config: config)
                } catch {
                    errors.append(error)
                }
            }
            if errors.count == TargetHost.individualHosts.count, let first = errors.first {
                throw first
            }
        }

        try storage.recordActiveAccount(id: account.id, for: target)
        var updated = account
        updated.lastUsed = Int64(Date().timeIntervalSince1970)
        try? storage.saveAccount(updated)
    }

    // MARK: - Desktop App / IDE Hot Switch

    private func switchDesktopHost(
        account: Account,
        host: TargetHost,
        appName: String,
        forceRestart: Bool,
        config: AppConfig
    ) throws {
        guard let storageDir = resolveStorageDirectory(for: host, config: config) else {
            throw SwitchError.hostStorageNotFound(appName)
        }

        try applyHostCredentials(storageDir: storageDir, account: account)
        try writeCliFileCredentials(account: account)
        _ = writeSystemKeychain(account: account)

        let appPattern = host == .ide ? "Antigravity IDE.app" : "Antigravity.app"
        let runningAppPIDs = systemBridge.findProcessPIDs(matchingPattern: appPattern)
        let isRunning = !runningAppPIDs.isEmpty

        if isRunning && !forceRestart {
            // Hot switch: terminate only the language_server subprocesses belonging to this host
            let lsPattern = host == .ide ? "Antigravity IDE.*language_server" : "Antigravity.app.*language_server"
            let killedPIDs = systemBridge.findProcessPIDs(matchingPattern: lsPattern)

            if !killedPIDs.isEmpty {
                systemBridge.terminateProcesses(pids: killedPIDs, force: false)
                Thread.sleep(forTimeInterval: 0.12)
                // Re-assert credentials after subprocess exits to beat exit-flush races
                try? applyHostCredentials(storageDir: storageDir, account: account)

                // Wait up to 1.5s for supervisor to respawn language_server
                let killedSet = Set(killedPIDs)
                var respawned = false
                for _ in 0..<15 {
                    Thread.sleep(forTimeInterval: 0.1)
                    let current = systemBridge.findProcessPIDs(matchingPattern: lsPattern)
                    if current.contains(where: { !killedSet.contains($0) }) {
                        respawned = true
                        break
                    }
                }
                if respawned { return }
            }

            // Fallback to full restart if language_server did not respawn cleanly
            systemBridge.terminateProcesses(pids: runningAppPIDs, force: false)
            Thread.sleep(forTimeInterval: 0.5)
            try? applyHostCredentials(storageDir: storageDir, account: account)
            _ = systemBridge.launchApplication(named: appName)
        } else if isRunning && forceRestart {
            systemBridge.terminateProcesses(pids: runningAppPIDs, force: false)
            Thread.sleep(forTimeInterval: 0.5)
            try? applyHostCredentials(storageDir: storageDir, account: account)
            _ = systemBridge.launchApplication(named: appName)
        } else if fileManager.fileExists(atPath: "/Applications/\(appName).app") {
            _ = systemBridge.launchApplication(named: appName)
        }
    }

    private func applyHostCredentials(storageDir: URL, account: Account) throws {
        // 1. Backup original device profile on first run & apply per-account hardware fingerprint
        let storageJSON = storageDir.appendingPathComponent("storage.json")
        if let currentDevice = DeviceFingerprintManager.readProfile(fromStorageJSON: storageJSON) {
            try? storage.saveOriginalDeviceProfileIfNeeded(currentDevice)
        }
        if let profile = account.deviceProfile, fileManager.fileExists(atPath: storageDir.path) {
            try? DeviceFingerprintManager.writeProfile(profile, toStorageJSON: storageJSON, storage: storage)
        }

        // 2. Inject state.vscdb if present
        let dbPath = storageDir.appendingPathComponent("state.vscdb")
        if fileManager.fileExists(atPath: dbPath.path) {
            try Self.injectSQLiteState(dbPath: dbPath, account: account)
        }
    }

    // MARK: - SQLite state.vscdb Injection (Tested & Spec-Compliant)

    public static func injectSQLiteState(dbPath: URL, account: Account) throws {
        let conn = try SQLiteConnection(path: dbPath.path, readOnly: false, busyTimeoutMs: 2000)

        let rawExpiry = account.token.expiryTimestamp > 0
            ? account.token.expiryTimestamp
            : Int64(Date().timeIntervalSince1970) + 3600
        let expirySecs = rawExpiry > 10_000_000_000 ? rawExpiry / 1000 : rawExpiry
        let expiryMs = expirySecs * 1000

        let oauthInfo = ProtobufWire.createOAuthInfo(
            accessToken: account.token.accessToken,
            refreshToken: account.token.refreshToken,
            expirySeconds: expirySecs,
            isGcpTos: account.token.isGcpTos,
            idToken: account.token.idToken,
            email: account.email
        )

        let existingTopic: Data = conn
            .querySingleString("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.oauthToken'")
            .flatMap { Data(base64Encoded: $0) } ?? Data()

        var topic = (try? ProtobufWire.removeUnifiedTopicEntry(from: existingTopic, targetKey: "oauthTokenInfoSentinelKey")) ?? Data()
        topic = (try? ProtobufWire.removeUnifiedTopicEntry(from: topic, targetKey: "authStateWithContextSentinelKey")) ?? topic

        // 1.1 Inject JSON authStateWithContextSentinelKey so frontend doesn't drop to /onboarding
        let authStateObj: [String: Any] = [
            "state": "signedIn",
            "context": [
                "project": account.token.projectId ?? "aicode-consumers",
                "showProjectError": false,
                "errorMessage": "",
                "ineligibleMessage": ""
            ],
            "token": [
                "accessToken": account.token.accessToken,
                "refreshToken": account.token.refreshToken,
                "expiry": expiryMs
            ]
        ]
        if let authStateBytes = try? JSONSerialization.data(withJSONObject: authStateObj) {
            topic.append(ProtobufWire.createUnifiedRawTopicEntry(
                sentinelKey: "authStateWithContextSentinelKey",
                rawPayload: authStateBytes
            ))
        }

        // 1.2 Inject Protobuf oauthTokenInfoSentinelKey
        topic.append(ProtobufWire.createUnifiedTopicEntry(
            sentinelKey: "oauthTokenInfoSentinelKey",
            payload: oauthInfo
        ))

        try conn.execute(
            "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('antigravityUnifiedStateSync.oauthToken', ?1)",
            bindings: [topic.base64EncodedString()]
        )

        // 2. Inject antigravityUnifiedStateSync.userStatus
        let userStatusPayload = ProtobufWire.createMinimalUserStatusPayload(email: account.email)
        let userStatusB64 = ProtobufWire.createUnifiedStateEntryBase64(sentinelKey: "userStatusSentinelKey", payload: userStatusPayload)
        try conn.execute(
            "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('antigravityUnifiedStateSync.userStatus', ?1)",
            bindings: [userStatusB64]
        )

        // 3. Sync cloudcode.userState
        let cloudcodeState: [String: Any] = [
            "state": "signedIn",
            "context": [
                "project": account.token.projectId ?? "",
                "showProjectError": false,
                "errorMessage": ""
            ],
            "user": [
                "email": account.email,
                "name": account.name ?? account.email
            ]
        ]
        if let stateData = try? JSONSerialization.data(withJSONObject: cloudcodeState),
           let stateStr = String(data: stateData, encoding: .utf8) {
            try? conn.execute(
                "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('cloudcode.userState', ?1)",
                bindings: [stateStr]
            )
        }

        // 4. Sync or clear enterprise project preference
        if let pid = account.token.projectId?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
            let prefPayload = ProtobufWire.encodeStringField(fieldNumber: 1, value: pid)
            let prefB64 = ProtobufWire.createUnifiedStateEntryBase64(sentinelKey: "enterpriseGcpProjectId", payload: prefPayload)
            try? conn.execute(
                "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('antigravityUnifiedStateSync.enterprisePreferences', ?1)",
                bindings: [prefB64]
            )
        } else {
            try? conn.execute("DELETE FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.enterprisePreferences'")
        }

        // 5. Device fingerprint isolation inside state.vscdb
        if let profile = account.deviceProfile {
            try? conn.execute("INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('storage.serviceMachineId', ?1)", bindings: [profile.devDeviceId])
            try? conn.execute("INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('telemetry.serviceMachineId', ?1)", bindings: [profile.devDeviceId])
            try? conn.execute("DELETE FROM ItemTable WHERE key = 'telemetry.currentSessionId'")
        }

        // 6. Onboarding & disclaimer bypass + remove legacy stale UserID state
        let tosStr = account.token.isGcpTos ? "true" : "false"
        let kvPairs: [(String, String)] = [
            ("antigravityOnboarding", "true"),
            ("antigravity.notification.didAskUserForPermission", "true"),
            ("terminal.integrated.showTerminalConfigPrompt", "false"),
            ("antigravityChangelog/lastVersion", "9.9.9"),
            ("agy.onboarding.lastLoginUsername", account.email),
            ("agy.onboarding.lastLoginIsGcpTos", tosStr),
            ("jetski.onboarding.lastLoginUsername", account.email),
            ("jetski.onboarding.lastLoginIsGcpTos", tosStr)
        ]
        for (k, v) in kvPairs {
            try? conn.execute("INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?1, ?2)", bindings: [k, v])
        }
        try? conn.execute("DELETE FROM ItemTable WHERE key = 'jetskiStateSync.agentManagerInitState'")
    }

    public static func readActiveEmail(fromSQLite dbPath: URL) -> String? {
        guard FileManager.default.fileExists(atPath: dbPath.path),
              let conn = try? SQLiteConnection(path: dbPath.path, readOnly: true, busyTimeoutMs: 500) else {
            return nil
        }

        if let usB64 = conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.userStatus'"),
           let (_, payload) = try? ProtobufWire.decodeUnifiedStateEntry(base64String: usB64, preferredKey: "userStatusSentinelKey") {
            for field in [UInt32(3), UInt32(7)] {
                if let bytes = try? ProtobufWire.findField(in: payload, fieldNumber: field),
                   let email = String(data: bytes, encoding: .utf8),
                   email.contains("@") {
                    return email
                }
            }
        }

        if let ccJson = conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'cloudcode.userState'"),
           let data = ccJson.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let user = obj["user"] as? [String: Any],
           let email = user["email"] as? String,
           email.contains("@") {
            return email
        }

        if let email = conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'agy.onboarding.lastLoginUsername'"),
           email.contains("@") {
            return email
        }

        return nil
    }

    public static func extractRefreshToken(fromSQLite dbPath: URL) -> String? {
        guard FileManager.default.fileExists(atPath: dbPath.path),
              let conn = try? SQLiteConnection(path: dbPath.path, readOnly: true, busyTimeoutMs: 500) else {
            return nil
        }

        if let outerB64 = conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.oauthToken'") {
            if let (key, blob) = try? ProtobufWire.decodeUnifiedStateEntry(base64String: outerB64, preferredKey: "oauthTokenInfoSentinelKey"),
               key == "oauthTokenInfoSentinelKey",
               let rtBytes = try? ProtobufWire.findField(in: blob, fieldNumber: 3),
               let rt = String(data: rtBytes, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rt.isEmpty {
                return rt
            }
            if let (key, jsonBytes) = try? ProtobufWire.decodeUnifiedStateEntry(base64String: outerB64, preferredKey: "authStateWithContextSentinelKey"),
               key == "authStateWithContextSentinelKey",
               let obj = try? JSONSerialization.jsonObject(with: jsonBytes) as? [String: Any],
               let tokenObj = obj["token"] as? [String: Any],
               let rt = tokenObj["refreshToken"] as? String,
               !rt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return rt.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    // MARK: - ACP Plugin & agy CLI Switching

    private func switchAcpPlugin(account: Account, config: AppConfig) throws {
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
        try storage.atomicWriteSecure(tokenData, to: acpDir.appendingPathComponent("acp_token.json"))

        // Ensure settings.json has auth.type = "oauth-personal"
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
        try storage.atomicWriteSecure(settingsData, to: settingsURL)

        // Write Keychain entry (service="gemini", account="antigravity-acp") via security -i stdin pipe
        if let tokenStr = String(data: tokenData, encoding: .utf8) {
            writeKeychainViaSecurityStdin(service: "gemini", accountName: "antigravity-acp", secret: tokenStr)
        }

        // Restart agy_acp_server daemon so it reloads credentials
        let pids = systemBridge.findProcessPIDs(matchingPattern: "agy_acp_server")
        if !pids.isEmpty {
            systemBridge.terminateProcesses(pids: pids, force: false)
        }
    }

    private func switchCliAgy(account: Account) throws {
        try writeCliFileCredentials(account: account)
        _ = writeSystemKeychain(account: account)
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
            try storage.atomicWriteSecure(data, to: geminiDir.appendingPathComponent("oauth_creds.json"))
        }

        let activeObj: [String: Any] = [
            "active": account.email,
            "old": []
        ]
        if let data = try? JSONSerialization.data(withJSONObject: activeObj, options: [.prettyPrinted, .sortedKeys]) {
            try storage.atomicWriteSecure(data, to: geminiDir.appendingPathComponent("google_accounts.json"))
        }
    }

    @discardableResult
    private func writeSystemKeychain(account: Account) -> Bool {
        let rawExpiry = account.token.expiryTimestamp > 0
            ? account.token.expiryTimestamp
            : Int64(Date().timeIntervalSince1970) + 3600
        let expirySecs = rawExpiry > 10_000_000_000 ? rawExpiry / 1000 : rawExpiry
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let expiryStr = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(expirySecs)))

        var payload: [String: Any] = [
            "token": [
                "access_token": account.token.accessToken,
                "token_type": "Bearer",
                "refresh_token": account.token.refreshToken,
                "expiry": expiryStr,
                "expires_in": 3599
            ],
            "auth_method": "consumer",
            "id_token_email": account.email
        ]
        if let idToken = account.token.idToken {
            payload["id_token"] = idToken
        }

        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else {
            return false
        }
        let encoded = "go-keyring-base64:\(jsonData.base64EncodedString())"
        return writeKeychainViaSecurityStdin(service: "gemini", accountName: "antigravity", secret: encoded)
    }

    @discardableResult
    private func writeKeychainViaSecurityStdin(service: String, accountName: String, secret: String) -> Bool {
        _ = systemBridge.runCommand("/usr/bin/security", arguments: ["delete-generic-password", "-s", service, "-a", accountName], stdin: nil)
        let escaped = secret
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        let cmd = "add-generic-password -U -s \"\(service)\" -a \"\(accountName)\" -w \"\(escaped)\" -A\n"
        let res = systemBridge.runCommand("/usr/bin/security", arguments: ["-i"], stdin: cmd)
        return res.exitCode == 0
    }

    // MARK: - Host Active Account Detection & Doctor

    public func detectActiveHosts(accounts: [Account], config: AppConfig) -> [HostActiveStatus] {
        let index = storage.loadIndex()
        let emailMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.email.lowercased(), $0.id) })
        let idMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.email) })

        return TargetHost.individualHosts.map { host in
            let dir = resolveStorageDirectory(for: host, config: config)
            switch host {
            case .app:
                let appExists = fileManager.fileExists(atPath: "/Applications/Antigravity.app")
                    || (dir.map { fileManager.fileExists(atPath: $0.appendingPathComponent("state.vscdb").path) } ?? false)
                let running = !systemBridge.findProcessPIDs(matchingPattern: "Antigravity.app").isEmpty
                let dbEmail = dir.flatMap { Self.readActiveEmail(fromSQLite: $0.appendingPathComponent("state.vscdb")) }
                let fallbackEmail = index.currentClassicAccountId.flatMap { idMap[$0] }
                let email = dbEmail ?? fallbackEmail
                return HostActiveStatus(
                    host: .app,
                    installed: appExists,
                    running: running,
                    activeEmail: email,
                    matchedAccountId: email.flatMap { emailMap[$0.lowercased()] } ?? index.currentClassicAccountId,
                    storagePath: dir?.path
                )

            case .ide:
                let ideExists = fileManager.fileExists(atPath: "/Applications/Antigravity IDE.app")
                    || (dir.map { fileManager.fileExists(atPath: $0.appendingPathComponent("state.vscdb").path) } ?? false)
                let running = !systemBridge.findProcessPIDs(matchingPattern: "Antigravity IDE.app").isEmpty
                let dbEmail = dir.flatMap { Self.readActiveEmail(fromSQLite: $0.appendingPathComponent("state.vscdb")) }
                let fallbackEmail = index.currentIdeAccountId.flatMap { idMap[$0] }
                let email = dbEmail ?? fallbackEmail
                return HostActiveStatus(
                    host: .ide,
                    installed: ideExists,
                    running: running,
                    activeEmail: email,
                    matchedAccountId: email.flatMap { emailMap[$0.lowercased()] } ?? index.currentIdeAccountId,
                    storagePath: dir?.path
                )

            case .plugin:
                let tokenPath = dir?.appendingPathComponent("acp_token.json")
                let installed = tokenPath.map { fileManager.fileExists(atPath: $0.path) } ?? false
                let running = !systemBridge.findProcessPIDs(matchingPattern: "agy_acp_server").isEmpty
                let email = index.currentAcpAccountId.flatMap { idMap[$0] }
                return HostActiveStatus(
                    host: .plugin,
                    installed: installed,
                    running: running,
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
                let cliInstalled = fileManager.fileExists(atPath: activeFile.path)
                    || fileManager.fileExists(atPath: "/usr/local/bin/agy")
                    || fileManager.fileExists(atPath: "/opt/homebrew/bin/agy")
                    || fileManager.fileExists(atPath: homeDir.appendingPathComponent(".local/bin/agy").path)
                let email = fileEmail ?? index.currentAgyAccountId.flatMap { idMap[$0] }
                return HostActiveStatus(
                    host: .agy,
                    installed: cliInstalled,
                    running: !systemBridge.findProcessPIDs(matchingPattern: "agy").isEmpty,
                    activeEmail: email,
                    matchedAccountId: email.flatMap { emailMap[$0.lowercased()] } ?? index.currentAgyAccountId,
                    storagePath: dir?.path
                )

            case .all:
                return HostActiveStatus(host: .all, installed: false, running: false, activeEmail: nil, matchedAccountId: nil, storagePath: nil)
            }
        }
    }

    public func runDiagnostics(config: AppConfig, fingerprint: HubFingerprint) -> [DiagnosticCheckItem] {
        var items: [DiagnosticCheckItem] = []

        // 1. Independent Data Directory
        let dataExists = fileManager.fileExists(atPath: storage.baseURL.path)
        items.append(DiagnosticCheckItem(
            title: "独立数据目录",
            detail: "\(storage.baseURL.path)（独立运行，不修改 ~/.antigravity_tools）",
            severity: dataExists ? .ok : .error
        ))

        // 2. Hub Fingerprint
        items.append(DiagnosticCheckItem(
            title: "出站 Hub 指纹",
            detail: "v\(fingerprint.version) · CL \(fingerprint.changelist)（来源: \(fingerprint.source)）",
            severity: fingerprint.source == "local" ? .ok : .warning
        ))

        // 3. 4-Host Storage Check
        let hosts = detectActiveHosts(accounts: storage.listAccounts(), config: config)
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

        // 4. Local Telemetry Directory
        let geminiDir = homeDir.appendingPathComponent(".gemini/antigravity", isDirectory: true)
        let hasTelemetry = fileManager.fileExists(atPath: geminiDir.appendingPathComponent("conversations").path)
            || fileManager.fileExists(atPath: geminiDir.appendingPathComponent("brain").path)
        items.append(DiagnosticCheckItem(
            title: "本地零代理遥测数据源",
            detail: hasTelemetry ? "已发现 \(geminiDir.path)（只读解析）" : "暂未发现本地会话记录目录",
            severity: hasTelemetry ? .ok : .warning
        ))

        return items
    }
}
