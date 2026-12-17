import AntigravityCore
import AntigravityDomain
import AntigravityInfra
import Foundation
import Synchronization
import XCTest

final class AntigravityCoreTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("antigravity-core-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    private func sampleAccount(
        id: String = UUID().uuidString,
        email: String = "alice@gmail.com",
        gemini: Double = 80,
        claude: Double = 60,
        tier: String = "PRO",
        priority: Int = 50,
        lastUsed: Int64 = 1000,
        projectId: String? = "proj-123",
        isGcpTos: Bool = false,
        tags: [String] = []
    ) -> Account {
        let token = TokenInfo(
            accessToken: "ya29.test-access-\(id)",
            refreshToken: "1//test-refresh-\(id)",
            expiryTimestamp: 1_900_000_000,
            projectId: projectId,
            idToken: "eyJ.fake.jwt",
            isGcpTos: isGcpTos
        )
        let quota = QuotaSummary(
            geminiPercentage: gemini,
            claudePercentage: claude,
            subscriptionTier: tier,
            quotaGroups: [
                QuotaGroup(displayName: "Gemini", buckets: [
                    QuotaBucket(bucketId: "gemini-5h", window: "5h", remainingFraction: gemini / 100.0, resetTime: "2099-01-01T05:00:00Z"),
                    QuotaBucket(bucketId: "gemini-weekly", window: "weekly", remainingFraction: 0.9, resetTime: "2099-01-07T00:00:00Z")
                ]),
                QuotaGroup(displayName: "Claude", buckets: [
                    QuotaBucket(bucketId: "claude-5h", window: "5h", remainingFraction: claude / 100.0, resetTime: "2099-01-01T04:00:00Z"),
                    QuotaBucket(bucketId: "claude-weekly", window: "weekly", remainingFraction: 0.85, resetTime: "2099-01-07T00:00:00Z")
                ])
            ],
            models: [
                ModelQuota(name: "gemini-3.8-flash", percentage: gemini, resetTime: "2099-01-01T05:00:00Z"),
                ModelQuota(name: "claude-sonnet-4-6", percentage: claude, resetTime: "2099-01-01T04:00:00Z")
            ]
        )
        return Account(
            id: id,
            email: email,
            name: "Alice",
            priority: priority,
            token: token,
            deviceProfile: DeviceFingerprintGenerator.generateProfile(),
            quota: quota,
            tags: tags,
            lastUsed: lastUsed
        )
    }

    // MARK: - Actor Storage & Backup Tests

    func testStorageCRUDReorderAndBackupImportExport() async throws {
        let dir = try makeTempDir()
        let store = try AccountStore(baseURL: dir)

        let a1 = sampleAccount(id: "acc-1", email: "one@gmail.com", tags: ["work"])
        let a2 = sampleAccount(id: "acc-2", email: "two@gmail.com", tags: ["personal"])
        try await store.saveAccount(a1)
        try await store.saveAccount(a2)

        let initialIds = await store.listAccounts().map(\.id)
        XCTAssertEqual(initialIds, ["acc-1", "acc-2"])

        try await store.reorderAccounts(orderedIds: ["acc-2", "acc-1"])
        let reorderedIds = await store.listAccounts().map(\.id)
        XCTAssertEqual(reorderedIds, ["acc-2", "acc-1"])

        let backupData = try await store.exportBackupData()
        let dir2 = try makeTempDir()
        let store2 = try AccountStore(baseURL: dir2)
        let importedCount = try await store2.importBackupData(backupData)
        XCTAssertEqual(importedCount, 2)
        let importedList = await store2.listAccounts()
        XCTAssertEqual(importedList.count, 2)

        XCTAssertFalse(AccountStore.isSafeAccountId("../escape"))
        XCTAssertFalse(AccountStore.isSafeAccountId("a/b"))
        XCTAssertTrue(AccountStore.isSafeAccountId("acc-safe_123"))
    }

    // MARK: - Protobuf & SQLite State Injection Tests

    func testProtobufAndSQLiteStateInjectionRoundTrip() throws {
        let dir = try makeTempDir()
        let dbURL = dir.appendingPathComponent("state.vscdb")

        let conn = try SQLiteConnection(path: dbURL.path, readOnly: false)
        try conn.execute("CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT)")
        try conn.execute("INSERT INTO ItemTable (key, value) VALUES ('jetskiStateSync.agentManagerInitState', 'stale')")

        let corp = sampleAccount(id: "corp-1", email: "corp@company.com", projectId: "vertex-prod-1", isGcpTos: true)
        try SQLiteStateInjector.injectSQLiteState(dbPath: dbURL, account: corp)

        XCTAssertEqual(SQLiteStateInjector.readActiveEmail(fromSQLite: dbURL), "corp@company.com")
        XCTAssertEqual(SQLiteStateInjector.extractRefreshToken(fromSQLite: dbURL), "1//test-refresh-corp-1")
        XCTAssertEqual(conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'agy.onboarding.lastLoginUsername'"), "corp@company.com")
        XCTAssertEqual(conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'agy.onboarding.lastLoginIsGcpTos'"), "true")
        XCTAssertNil(conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'jetskiStateSync.agentManagerInitState'"))
        XCTAssertNotNil(conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.enterprisePreferences'"))

        let oauthB64 = try XCTUnwrap(conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.oauthToken'"))
        let (authKey, authJSONData) = try ProtobufWire.decodeUnifiedStateEntry(base64String: oauthB64, preferredKey: "authStateWithContextSentinelKey")
        XCTAssertEqual(authKey, "authStateWithContextSentinelKey")
        let authStr = String(data: authJSONData, encoding: .utf8) ?? ""
        XCTAssertTrue(authStr.contains("\"signedIn\""))
        XCTAssertTrue(authStr.contains("vertex-prod-1"))

        let personal = sampleAccount(id: "pers-1", email: "me@gmail.com", projectId: nil, isGcpTos: false)
        try SQLiteStateInjector.injectSQLiteState(dbPath: dbURL, account: personal)
        XCTAssertEqual(SQLiteStateInjector.readActiveEmail(fromSQLite: dbURL), "me@gmail.com")
        XCTAssertNil(conn.querySingleString("SELECT value FROM ItemTable WHERE key = 'antigravityUnifiedStateSync.enterprisePreferences'"))
    }

    // MARK: - Quota Parsing & Ban Classification Tests

    func testQuotaMergeAndBanClassification() {
        let summaryJSON: [String: Any] = [
            "groups": [
                [
                    "displayName": "Gemini Pool",
                    "buckets": [
                        ["bucketId": "gemini-5h", "window": "5h", "remainingFraction": 0.40, "resetTime": ""],
                        ["bucketId": "gemini-weekly", "window": "weekly", "remainingFraction": 0.85, "resetTime": "2099-01-10T00:00:00Z"]
                    ]
                ],
                [
                    "displayName": "Claude 3P",
                    "buckets": [
                        ["bucketId": "claude-5h", "window": "5h", "remainingFraction": 0.90, "resetTime": "2099-01-01T05:00:00Z"],
                        ["bucketId": "claude-weekly", "window": "weekly", "remainingFraction": 0.25, "resetTime": "2099-01-08T00:00:00Z"]
                    ]
                ]
            ]
        ]

        let modelsJSON: [String: Any] = [
            "models": [
                "gemini-3.8-flash": [
                    "displayName": "Gemini 3.8 Flash",
                    "quotaInfo": ["remainingFraction": 0.40, "resetTime": ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600))]
                ],
                "claude-sonnet-4-6": [
                    "displayName": "Claude Sonnet 4.6",
                    "quotaInfo": ["remainingFraction": 0.25, "resetTime": ISO8601DateFormatter().string(from: Date().addingTimeInterval(7200))]
                ]
            ]
        ]

        let merged = QuotaParser.mergeQuotaResponses(summaryJSON: summaryJSON, modelsJSON: modelsJSON)
        XCTAssertEqual(merged.effectiveGeminiPercentage ?? -1, 40.0, accuracy: 0.1)
        XCTAssertEqual(merged.effectiveClaudePercentage ?? -1, 25.0, accuracy: 0.1)
        XCTAssertEqual(merged.models.count, 2)

        XCTAssertEqual(QuotaParser.classifyBanProbeResponse(status: 200, body: "{\"candidates\":[]}"), .notBanned)
        let banOutcome = QuotaParser.classifyBanProbeResponse(
            status: 403,
            body: "{\"error\":{\"message\":\"Violation of Terms of Service\",\"details\":[{\"reason\":\"TOS_VIOLATION\",\"metadata\":{\"appeal_url\":\"https://support.google.com/appeal\"}}]}}"
        )
        if case .banned(let info) = banOutcome {
            XCTAssertEqual(info.code, "TOS_VIOLATION")
            XCTAssertEqual(info.appealURL, "https://support.google.com/appeal")
        } else {
            XCTFail("Expected banned outcome")
        }

        let validationOutcome = QuotaParser.classifyBanProbeResponse(
            status: 403,
            body: "{\"error\":{\"message\":\"VALIDATION_REQUIRED: please verify your account at https://accounts.google.com/verify\"}}"
        )
        if case .validationRequired(let url, _) = validationOutcome {
            XCTAssertEqual(url, "https://accounts.google.com/verify")
        } else {
            XCTFail("Expected validationRequired outcome, got \(validationOutcome)")
        }

        XCTAssertEqual(QuotaParser.classifyBanProbeResponse(status: 429, body: "{\"error\":{\"message\":\"quota exhausted\"}}"), .notBanned)
        XCTAssertEqual(QuotaParser.classifyBanProbeResponse(status: 401, body: "{\"error\":{\"message\":\"UNAUTHENTICATED\"}}"), .unauthorized)

        let forbiddenOutcome = QuotaParser.classifyBanProbeResponse(
            status: 403,
            body: "{\"error\":{\"message\":\"UNSUPPORTED_LOCATION: not available in your region\"}}"
        )
        if case .forbidden(let code, _) = forbiddenOutcome {
            XCTAssertEqual(code, "UNSUPPORTED_LOCATION")
        } else {
            XCTFail("Expected forbidden outcome, got \(forbiddenOutcome)")
        }

        let suspendedOutcome = QuotaParser.classifyBanProbeResponse(
            status: 403,
            body: "{\"error\":{\"message\":\"CONSUMER_SUSPENDED: access has been revoked\"}}"
        )
        if case .banned = suspendedOutcome {
            // Expected
        } else {
            XCTFail("Expected banned outcome for CONSUMER_SUSPENDED, got \(suspendedOutcome)")
        }
    }

    // MARK: - Smart Pick Strategy Tests

    func testSmartPickStrategies() {
        let freeHigh = sampleAccount(id: "free-high", email: "free@gmail.com", gemini: 95, claude: 90, tier: "FREE", priority: 20, lastUsed: 300)
        let ultraMid = sampleAccount(id: "ultra-mid", email: "ultra@gmail.com", gemini: 60, claude: 70, tier: "ULTRA", priority: 80, lastUsed: 200)
        let proIdle = sampleAccount(id: "pro-idle", email: "pro@gmail.com", gemini: 50, claude: 55, tier: "PRO", priority: 60, lastUsed: 10, tags: ["vip"])
        var bannedAcc = sampleAccount(id: "banned", email: "banned@gmail.com", gemini: 100, claude: 100, tier: "ULTRA", priority: 100)
        bannedAcc.banned = true

        let pool = [freeHigh, ultraMid, proIdle, bannedAcc]

        let maxPick = SmartPickEngine.pickBest(from: pool, filter: AccountSelectionFilter(strategy: .maxQuota, preferPool: .balanced))
        XCTAssertEqual(maxPick?.account.id, "free-high")

        let tierPick = SmartPickEngine.pickBest(from: pool, filter: AccountSelectionFilter(strategy: .tierFirst, preferPool: .balanced))
        XCTAssertEqual(tierPick?.account.id, "ultra-mid")

        let lruPick = SmartPickEngine.pickBest(from: pool, filter: AccountSelectionFilter(strategy: .leastUsed, preferPool: .balanced))
        XCTAssertEqual(lruPick?.account.id, "pro-idle")

        let tagPick = SmartPickEngine.pickBest(from: pool, filter: AccountSelectionFilter(strategy: .maxQuota, requiredTag: "vip"))
        XCTAssertEqual(tagPick?.account.id, "pro-idle")
    }

    // MARK: - Device Fingerprint & OAuth Code Extraction Tests

    func testDeviceFingerprintFormatAndOAuthCodeExtraction() throws {
        let profile = DeviceFingerprintGenerator.generateProfile()
        XCTAssertTrue(profile.machineId.hasPrefix("auth0|user_"))
        XCTAssertEqual(profile.machineId.count, "auth0|user_".count + 32)
        XCTAssertTrue(profile.sqmId.hasPrefix("{") && profile.sqmId.hasSuffix("}"))

        let code1 = OAuthClient.extractCode(from: "http://127.0.0.1:54321/oauth-callback?state=abc&code=4%2F0AfJohTest&scope=email")
        XCTAssertEqual(code1, "4/0AfJohTest")

        let code2 = OAuthClient.extractCode(from: "  4/rawCode123  ")
        XCTAssertEqual(code2, "4/rawCode123")
    }

    // MARK: - Telemetry Parser & Actor Repository Tests

    func testTelemetryJSONLParsingAndTPS() {
        let sampleJSONL = """
        {"type":"USER_INPUT","source":"USER","created_at":"2026-11-28T10:00:00Z","content":"The user changed setting `Model Selection` from None to Claude Sonnet 4.6."}
        {"type":"PLANNER_RESPONSE","source":"MODEL","step_index":1,"created_at":"2026-11-28T10:00:01Z","input_tokens":1200,"output_tokens":300,"cache_read_tokens":4800,"thinking":"abcdef12","tool_calls":[{"name":"read_file"}]}
        {"type":"GENERIC","source":"MODEL","step_index":2,"created_at":"2026-11-28T10:00:04Z"}
        """
        let parsed = TelemetryParser.parseTranscriptJSONL(sampleJSONL, conversationId: "conv-abc", workspaceName: "DemoApp")
        XCTAssertEqual(parsed.turns.count, 1)
        XCTAssertEqual(parsed.turns[0].model, "Claude Sonnet 4.6")
        XCTAssertEqual(parsed.turns[0].durationMs, 3000)
        XCTAssertEqual(parsed.turns[0].tps, 100.0, accuracy: 0.1)
        XCTAssertEqual(parsed.turns[0].cacheHitRate, 80.0, accuracy: 0.1)
        XCTAssertEqual(parsed.toolCalls.count, 1)
        XCTAssertEqual(parsed.toolCalls[0].name, "read_file")
    }

    // MARK: - Async HostSwitchService Hot-Switch & Keychain Verification

    private final class MockSystemEnvironment: SystemEnvironmentProtocol {
        struct State: Sendable {
            var terminatedPIDs: [(pids: [Int32], force: Bool)] = []
            var gracefulQuits: [String] = []
            var forceTerminates: [String] = []
            var launchedApps: [String] = []
            var keychainWrites: [(service: String, account: String)] = []
            var lsPIDs: [Int32] = [1001]
            var appPIDs: [Int32] = [500]
            var workspaceRunning: Bool = true
            var lsPollsAfterKill: Int = 0
            var lsRespawnAfterPolls: Int? = 2
            var gracefulQuitSucceeds: Bool = true
            var forceQuitClearsApp: Bool = true
            var launchSucceedsOnAttempt: Int = 1
            var launchObservedRunningAppBeforeLaunch: Bool = false
        }

        private let state: Mutex<State>

        init(_ configure: (inout State) -> Void = { _ in }) {
            var initial = State()
            configure(&initial)
            self.state = Mutex(initial)
        }

        func runCommand(_ executable: String, arguments: [String], stdin: String?) async -> ProcessExecutionResult {
            ProcessExecutionResult(exitCode: 0, stdout: "", stderr: "")
        }

        func findProcessPIDs(matchingPattern pattern: String) async -> [Int32] {
            state.withLock { st in
                if pattern.contains("language_server") {
                    if st.lsPIDs.isEmpty, let respawnTarget = st.lsRespawnAfterPolls {
                        st.lsPollsAfterKill += 1
                        if st.lsPollsAfterKill >= respawnTarget {
                            st.lsPIDs = [2002]
                        }
                    }
                    return st.lsPIDs
                }
                if pattern.contains("Antigravity") {
                    return st.appPIDs
                }
                return []
            }
        }

        func terminateProcesses(pids: [Int32], force: Bool) async {
            state.withLock { st in
                st.terminatedPIDs.append((pids, force))
                let set = Set(pids)
                st.lsPIDs.removeAll { set.contains($0) }
                if force {
                    st.appPIDs.removeAll { set.contains($0) }
                    if st.appPIDs.isEmpty {
                        st.workspaceRunning = false
                    }
                }
            }
        }

        func requestGracefulQuit(appName: String, bundleIdentifier: String?) async -> Bool {
            state.withLock { st in
                st.gracefulQuits.append(appName)
                if st.gracefulQuitSucceeds {
                    st.appPIDs = []
                    st.lsPIDs = []
                    st.workspaceRunning = false
                }
                return true
            }
        }

        func forceTerminateApplication(appName: String, bundleIdentifier: String?) async {
            state.withLock { st in
                st.forceTerminates.append(appName)
                if st.forceQuitClearsApp {
                    st.workspaceRunning = false
                }
            }
        }

        func isApplicationRunning(appName: String, bundleIdentifier: String?) async -> Bool {
            state.withLock { $0.workspaceRunning }
        }

        func installedApplicationURL(named appName: String, bundleIdentifier: String?) async -> URL? {
            URL(fileURLWithPath: "/Applications/\(appName).app", isDirectory: true)
        }

        func launchApplication(named appName: String) async -> Bool {
            state.withLock { st in
                if st.workspaceRunning || !st.appPIDs.isEmpty {
                    st.launchObservedRunningAppBeforeLaunch = true
                }
                st.launchedApps.append(appName)
                if st.launchedApps.count >= st.launchSucceedsOnAttempt {
                    st.appPIDs = [9001]
                    st.workspaceRunning = true
                }
                return true
            }
        }

        func writeKeychainGenericPassword(service: String, accountName: String, secret: String) async -> Bool {
            state.withLock { $0.keychainWrites.append((service, accountName)) }
            return true
        }

        func openFolderInFinder(_ path: String) async {}
        func openURLInBrowser(_ url: URL) async {}

        func snapshot() -> State {
            state.withLock { $0 }
        }
    }

    private var fastTiming: SwitchTimingConfiguration {
        SwitchTimingConfiguration(
            pollIntervalMs: 5,
            languageServerExitTimeoutMs: 40,
            languageServerForceKillAfterMs: 25,
            languageServerRespawnTimeoutMs: 120,
            gracefulQuitTimeoutMs: 40,
            forceKillWaitTimeoutMs: 40,
            postExitSettleMs: 5,
            launchVerifyTimeoutMs: 30,
            launchRetryDelayMs: 5
        )
    }

    func testAsyncHotSwitchWaitsPastCooldownAndRestartsOnlyLanguageServer() async throws {
        let home = try makeTempDir()
        let storeDir = home.appendingPathComponent(".antigravity_manager_swift", isDirectory: true)
        let appStorage = home.appendingPathComponent("Library/Application Support/Antigravity/User/globalStorage", isDirectory: true)
        try FileManager.default.createDirectory(at: appStorage, withIntermediateDirectories: true)

        let dbURL = appStorage.appendingPathComponent("state.vscdb")
        let conn = try SQLiteConnection(path: dbURL.path, readOnly: false)
        try conn.execute("CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT)")

        let store = try AccountStore(baseURL: storeDir)
        let acc = sampleAccount(id: "hot-1", email: "hot@gmail.com")
        try await store.saveAccount(acc)

        // Simulate Antigravity 2.x's 2s RESTART_COOLDOWN_MS (several empty polls before new LS appears).
        let mockSystem = MockSystemEnvironment {
            $0.lsRespawnAfterPolls = 6
        }
        let switcher = HostSwitchService(store: store, system: mockSystem, homeDirectory: home, timing: fastTiming)
        _ = try await switcher.switchAccount(id: acc.id, target: .app, forceRestart: false)

        let sysState = mockSystem.snapshot()
        XCTAssertEqual(sysState.terminatedPIDs.map(\.pids), [[1001]])
        XCTAssertEqual(sysState.terminatedPIDs.map(\.force), [false])
        XCTAssertTrue(sysState.gracefulQuits.isEmpty, "Hot switch should not quit full app when LS respawns")
        XCTAssertTrue(sysState.launchedApps.isEmpty, "Hot switch should not relaunch full app when LS respawns")
        XCTAssertEqual(sysState.keychainWrites.first?.service, "gemini")
        XCTAssertEqual(SQLiteStateInjector.readActiveEmail(fromSQLite: dbURL), "hot@gmail.com")
    }

    func testFallbackCleanRestartEscalatesStubbornAppAndLaunchesOnlyAfterZeroProcesses() async throws {
        let home = try makeTempDir()
        let storeDir = home.appendingPathComponent(".antigravity_manager_swift", isDirectory: true)
        let appStorage = home.appendingPathComponent("Library/Application Support/Antigravity/User/globalStorage", isDirectory: true)
        try FileManager.default.createDirectory(at: appStorage, withIntermediateDirectories: true)

        let dbURL = appStorage.appendingPathComponent("state.vscdb")
        let conn = try SQLiteConnection(path: dbURL.path, readOnly: false)
        try conn.execute("CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT)")

        let store = try AccountStore(baseURL: storeDir)
        let acc = sampleAccount(id: "fallback-1", email: "fallback@gmail.com")
        try await store.saveAccount(acc)

        // Simulate: LS does NOT respawn (e.g. hit MAX_RESTARTS=3), graceful quit is blocked
        // (e.g. Confirm Quit dialog), and first launch attempt races so retry brings app up.
        let mockSystem = MockSystemEnvironment {
            $0.lsRespawnAfterPolls = nil
            $0.gracefulQuitSucceeds = false
            $0.launchSucceedsOnAttempt = 2
        }
        let switcher = HostSwitchService(store: store, system: mockSystem, homeDirectory: home, timing: fastTiming)
        _ = try await switcher.switchAccount(id: acc.id, target: .app, forceRestart: false)

        let sysState = mockSystem.snapshot()
        XCTAssertEqual(sysState.gracefulQuits, ["Antigravity"])
        XCTAssertEqual(sysState.forceTerminates, ["Antigravity"])
        XCTAssertTrue(sysState.terminatedPIDs.contains(where: { $0.force && $0.pids.contains(500) }))
        XCTAssertFalse(sysState.launchObservedRunningAppBeforeLaunch, "Must never launch while old processes are still alive")
        XCTAssertEqual(sysState.launchedApps, ["Antigravity", "Antigravity"])
        XCTAssertTrue(sysState.workspaceRunning)
        XCTAssertEqual(SQLiteStateInjector.readActiveEmail(fromSQLite: dbURL), "fallback@gmail.com")
    }

    func testLocalOAuthCallbackServerCancellation() async throws {
        let server = LocalOAuthCallbackServer(expectedState: "test-state-123")
        let uri = try await server.start()
        XCTAssertTrue(uri.hasPrefix("http://127.0.0.1:"))

        let waitTask = Task {
            try await server.waitForCode()
        }
        try await Task.sleep(for: .milliseconds(40))
        await server.cancel()

        do {
            _ = try await waitTask.value
            XCTFail("Expected callbackCancelled error")
        } catch let err as OAuthError {
            XCTAssertEqual(err, .callbackCancelled)
        }
    }

    func testAccountPrivacyMaskAndLegacyAppConfigDecoding() throws {
        XCTAssertEqual(AccountPrivacyMask.maskEmail("steve.chou@gmail.com", masked: false), "steve.chou@gmail.com")
        XCTAssertEqual(AccountPrivacyMask.maskEmail("steve.chou@gmail.com", masked: true), "st•••u@g•••.com")
        XCTAssertEqual(AccountPrivacyMask.maskEmail("alex@company.io", masked: true), "a•••x@c•••.io")
        XCTAssertEqual(AccountPrivacyMask.maskEmail("ab@x.co", masked: true), "a••@•.co")
        XCTAssertEqual(AccountPrivacyMask.maskEmail("a@gmail.com", masked: true), "•@g•••.com")
        XCTAssertEqual(AccountPrivacyMask.maskIdentifier("12345678-abcd-ef90", masked: true), "1234••••ef90")

        let namedAccount = sampleAccount(email: "alice.work@gmail.com")
        XCTAssertEqual(AccountPrivacyMask.maskDisplayTitle(for: namedAccount, masked: false), "Alice")
        XCTAssertEqual(AccountPrivacyMask.maskDisplayTitle(for: namedAccount, masked: true), "A•••")

        var unnamedAccount = namedAccount
        unnamedAccount.name = nil
        XCTAssertEqual(AccountPrivacyMask.maskDisplayTitle(for: unnamedAccount, masked: true), "al•••k")

        // Ensure pre-maskAccountInfo config.json still decodes cleanly and preserves existing preferences.
        let legacyJSON = """
        {
          "theme": "dark",
          "quota_polling_enabled": false,
          "quota_polling_interval_minutes": 30,
          "startup_refresh": false,
          "refresh_concurrency": 3,
          "default_strategy": "tier-first",
          "default_pool_preference": "claude",
          "auto_switch_on_depleted": true,
          "auto_switch_threshold_percent": 10,
          "menu_bar_enabled": true,
          "force_restart_on_switch": true,
          "custom_paths": {}
        }
        """
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.theme, .dark)
        XCTAssertFalse(decoded.quotaPollingEnabled)
        XCTAssertEqual(decoded.quotaPollingIntervalMinutes, 30)
        XCTAssertEqual(decoded.defaultStrategy, .tierFirst)
        XCTAssertEqual(decoded.defaultPoolPreference, .claude)
        XCTAssertTrue(decoded.forceRestartOnSwitch)
        XCTAssertFalse(decoded.maskAccountInfo)
        XCTAssertTrue(decoded.lowQuotaAlertEnabled)
        XCTAssertEqual(decoded.autoSwitchThresholdPercent, 10)
        XCTAssertEqual(decoded.lowQuotaAutoSwitchDelaySeconds, 8)
        XCTAssertEqual(decoded.menuBarIconStyle, .dualBars)
        XCTAssertEqual(decoded.quotaDisplayWindow, .fiveHour)

        var styledCfg = AppConfig(menuBarIconStyle: .colorSpectrum, quotaDisplayWindow: .weekly)
        let styledData = try JSONEncoder().encode(styledCfg)
        let decodedStyled = try JSONDecoder().decode(AppConfig.self, from: styledData)
        XCTAssertEqual(decodedStyled.menuBarIconStyle, .colorSpectrum)
        XCTAssertEqual(decodedStyled.quotaDisplayWindow, .weekly)
        styledCfg.menuBarIconStyle = .dualRings
        XCTAssertEqual(MenuBarIconStyle.allCases.count, 13)
        XCTAssertEqual(QuotaDisplayWindow.allCases, [.fiveHour, .weekly, .bottleneck])

        let snap = DualPoolWindowSnapshot(
            fiveHourPercent: 95,
            fiveHourResetTime: "2026-12-09T05:00:00Z",
            weeklyPercent: 32,
            weeklyResetTime: "2026-12-14T00:00:00Z"
        )
        XCTAssertEqual(snap.percent(for: .fiveHour), 95)
        XCTAssertEqual(snap.percent(for: .weekly), 32)
        XCTAssertEqual(snap.percent(for: .bottleneck), 32)
        XCTAssertEqual(snap.resetTime(for: .fiveHour), "2026-12-09T05:00:00Z")
        XCTAssertEqual(snap.resetTime(for: .weekly), "2026-12-14T00:00:00Z")
        XCTAssertEqual(snap.resetTime(for: .bottleneck), "2026-12-14T00:00:00Z")

        let onlyFiveHour = DualPoolWindowSnapshot(
            fiveHourPercent: 80,
            fiveHourResetTime: "2026-12-09T05:00:00Z",
            weeklyPercent: nil,
            weeklyResetTime: nil
        )
        XCTAssertEqual(onlyFiveHour.percent(for: .weekly), 80)
        XCTAssertEqual(onlyFiveHour.resetTime(for: .weekly), "2026-12-09T05:00:00Z")
    }

    func testLowQuotaMonitorDetectsFiveHourBreachPicksHealthyReplacementAndDeduplicates() {
        let depleted = sampleAccount(id: "acc-low", email: "low@gmail.com", gemini: 85, claude: 1.5, tier: "PRO")
        let alsoClaudeLow = sampleAccount(id: "acc-also-low", email: "alsolow@gmail.com", gemini: 95, claude: 1.0, tier: "ULTRA")
        let healthy = sampleAccount(id: "acc-good", email: "good@gmail.com", gemini: 70, claude: 88, tier: "PRO")

        let hostStatuses: [HostActiveStatus] = [
            HostActiveStatus(host: .app, installed: true, running: true, activeEmail: depleted.email, matchedAccountId: depleted.id, storagePath: "/tmp/app"),
            HostActiveStatus(host: .ide, installed: true, running: false, activeEmail: depleted.email, matchedAccountId: depleted.id, storagePath: "/tmp/ide")
        ]

        var cfg = AppConfig(
            lowQuotaAlertEnabled: true,
            autoSwitchOnDepleted: true,
            autoSwitchThresholdPercent: 2,
            lowQuotaAutoSwitchDelaySeconds: 8
        )

        // Claude 5h = 1.5% < 2% must trigger and pick `acc-good` (NOT `acc-also-low` whose Claude 5h is 1%).
        let alert = LowQuotaMonitor.evaluate(
            accounts: [depleted, alsoClaudeLow, healthy],
            hostStatuses: hostStatuses,
            config: cfg
        )
        XCTAssertNotNil(alert)
        XCTAssertEqual(alert?.account.id, "acc-low")
        XCTAssertEqual(alert?.breaches.map(\.pool), [.claude5h])
        XCTAssertEqual(alert?.switchTarget, .all)
        XCTAssertEqual(alert?.recommendedCandidate?.account.id, "acc-good")
        XCTAssertEqual(alert?.autoSwitchEnabled, true)

        // Dismissed fingerprint suppresses repeated alerts for the same reset window.
        let suppressed = LowQuotaMonitor.evaluate(
            accounts: [depleted, alsoClaudeLow, healthy],
            hostStatuses: hostStatuses,
            config: cfg,
            dismissedFingerprints: [alert!.fingerprint]
        )
        XCTAssertNil(suppressed)

        // Raising threshold to 5% produces a new fingerprint and alerts again.
        cfg.autoSwitchThresholdPercent = 5
        let retriggered = LowQuotaMonitor.evaluate(
            accounts: [depleted, alsoClaudeLow, healthy],
            hostStatuses: hostStatuses,
            config: cfg,
            dismissedFingerprints: [alert!.fingerprint]
        )
        XCTAssertNotNil(retriggered)

        // Turning off lowQuotaAlertEnabled disables evaluation completely.
        cfg.lowQuotaAlertEnabled = false
        XCTAssertNil(
            LowQuotaMonitor.evaluate(
                accounts: [depleted, alsoClaudeLow, healthy],
                hostStatuses: hostStatuses,
                config: cfg
            )
        )

        // Exact boundary (2.0% <= 2%) and proto3 omitted zero (remainingFraction absent with resetTime)
        let exactBoundary = sampleAccount(id: "acc-edge", email: "edge@gmail.com", gemini: 2.0, claude: 100, tier: "PRO")
        let edgeHosts = [
            HostActiveStatus(host: .app, installed: true, running: true, activeEmail: exactBoundary.email, matchedAccountId: exactBoundary.id, storagePath: "/tmp/app")
        ]
        cfg.lowQuotaAlertEnabled = true
        cfg.autoSwitchThresholdPercent = 2
        let edgeAlert = LowQuotaMonitor.evaluate(accounts: [exactBoundary, healthy], hostStatuses: edgeHosts, config: cfg)
        XCTAssertNotNil(edgeAlert)
        XCTAssertEqual(edgeAlert?.breaches.map(\.pool), [.gemini5h])

        let protoZeroJSON: [String: Any] = [
            "models": [
                "gemini-4-neon-high": [
                    "displayName": "Gemini 4 Neon (High)",
                    "quotaInfo": ["resetTime": "2099-01-01T05:00:00Z"] // remainingFraction omitted == 0.0
                ],
                "gemini-2.5-flash": [
                    "displayName": "Gemini 2.5 Flash",
                    "quotaInfo": ["remainingFraction": 0.0010586666, "resetTime": "2099-01-01T05:00:00Z"]
                ],
                "tab_flash_lite_preview": [
                    "displayName": "Tab Preview" // no quotaInfo -> ignored in aggregate
                ],
                "claude-sonnet-5-5-high": [
                    "displayName": "Claude Sonnet 5.5 (High)",
                    "quotaInfo": ["remainingFraction": 1.0, "resetTime": "2099-01-01T05:00:00Z"]
                ]
            ]
        ]
        let parsedZero = QuotaParser.parseSingleQuotaJSON(protoZeroJSON)
        XCTAssertEqual(parsedZero.models.first(where: { $0.name == "gemini-4-neon-high" })?.percentage, 0.0)
        XCTAssertEqual(parsedZero.models.first(where: { $0.name == "gemini-2.5-flash" })?.percentage ?? -1, 0.10586666, accuracy: 0.001)
        XCTAssertEqual(parsedZero.effectiveGeminiPercentage ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(parsedZero.effectiveClaudePercentage ?? -1, 100.0, accuracy: 0.001)
    }

    // MARK: - Compact Menu Bar Email, Probe Model Selection & Mocked Network / Ban Guard Tests

    func testCompactMenuBarEmailAndProbeModelSelection() {
        XCTAssertEqual(AccountPrivacyMask.compactMenuBarEmail("alice@gmail.com", masked: false), "alice")
        XCTAssertEqual(AccountPrivacyMask.compactMenuBarEmail("Alice.Work@GMAIL.COM", masked: false), "Alice.Work")
        XCTAssertEqual(AccountPrivacyMask.compactMenuBarEmail("alice.work@gmail.com", masked: true), "al•••k")
        XCTAssertEqual(AccountPrivacyMask.compactMenuBarEmail("corp@company.io", masked: false), "corp@company.io")
        XCTAssertEqual(AccountPrivacyMask.compactMenuBarEmail("corp@company.io", masked: true), "c•••p@c•••.io")
        XCTAssertEqual(AccountPrivacyMask.compactMenuBarEmail("@gmail.com", masked: false), "@gmail.com")
        XCTAssertEqual(AccountPrivacyMask.compactMenuBarEmail("  ", masked: false), "")

        XCTAssertEqual(
            QuotaClient.selectProbeModels(from: []),
            ["gemini-2.5-flash-lite", "gemini-3.1-flash-lite"]
        )
        XCTAssertEqual(
            QuotaClient.selectProbeModels(from: ["claude-sonnet-4-6", "gemini-2.5-flash", "gemini-3.5-flash-lite"]),
            ["gemini-3.5-flash-lite", "gemini-2.5-flash"]
        )

        XCTAssertTrue(OAuthClient.isPermanentRevocationError(status: 400, body: "{\"error\":\"invalid_grant\"}"))
        XCTAssertTrue(OAuthClient.isPermanentRevocationError(status: 401, body: "unauthorized_client"))
        XCTAssertFalse(OAuthClient.isPermanentRevocationError(status: 500, body: "invalid_grant"))
        XCTAssertFalse(OAuthClient.isPermanentRevocationError(status: 400, body: "temporarily_unavailable"))
    }

    private final class MockHTTPProtocol: URLProtocol, @unchecked Sendable {
        typealias Handler = @Sendable (URLRequest) throws -> (Int, Data)

        private static let handlerStore = Mutex<Handler?>(nil)

        static func install(_ handler: @escaping Handler) -> URLSession {
            handlerStore.withLock { $0 = handler }
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [MockHTTPProtocol.self]
            return URLSession(configuration: config)
        }

        static func reset() {
            handlerStore.withLock { $0 = nil }
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            let handler = Self.handlerStore.withLock { $0 }
            guard let handler, let url = request.url else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            do {
                let (status, data) = try handler(request)
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: status,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }

        override func stopLoading() {}
    }

    private static func readHTTPBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    func testQuotaClientShortCircuitsOn403AndProbeFallsBackOn404() async {
        defer { MockHTTPProtocol.reset() }
        let seenURLs = Mutex<[String]>([])
        let seenProbeModels = Mutex<[String]>([])

        let session = MockHTTPProtocol.install { req in
            let urlStr = req.url?.absoluteString ?? ""
            seenURLs.withLock { $0.append(urlStr) }

            if urlStr.contains("retrieveUserQuotaSummary") || urlStr.contains("fetchAvailableModels") {
                let body = """
                {"error":{"message":"Violation of Terms of Service","details":[{"reason":"TOS_VIOLATION","metadata":{"appeal_url":"https://antigravity.google.com/appeal"}}]}}
                """
                return (403, Data(body.utf8))
            }

            if urlStr.contains(":generateContent") {
                let payload = (try? JSONSerialization.jsonObject(with: Self.readHTTPBody(req)) as? [String: Any]) ?? [:]
                let model = payload["model"] as? String ?? ""
                seenProbeModels.withLock { $0.append(model) }
                if model == "gemini-2.5-flash-lite" {
                    return (404, Data("{\"error\":{\"message\":\"NOT_FOUND\"}}".utf8))
                }
                let banBody = """
                {"error":{"message":"This service has been disabled in this account for violation of Terms of Service.","details":[{"reason":"TOS_VIOLATION","metadata":{"appeal_url":"https://antigravity.google.com/appeal"}}]}}
                """
                return (403, Data(banBody.utf8))
            }

            return (200, Data("{}".utf8))
        }

        let client = QuotaClient(session: session)

        // 1) fetchQuotaSafe in summary-only mode must short-circuit on first 403 (no sandbox/secondary retries, no models backfill)
        let quotaResult = await client.fetchQuotaSafe(accessToken: "tok", projectId: "proj-1", includeModels: false)
        if case .banned(let info) = quotaResult {
            XCTAssertEqual(info.code, "TOS_VIOLATION")
            XCTAssertEqual(info.appealURL, "https://antigravity.google.com/appeal")
        } else {
            XCTFail("Expected .banned from 403 TOS_VIOLATION, got \(quotaResult)")
        }
        let quotaURLs = seenURLs.withLock { $0 }
        XCTAssertEqual(quotaURLs.count, 1, "403 must short-circuit immediately without hitting fallback endpoints")

        // 2) probeAccountBan falls back from 404 model to second candidate model and detects ban
        let probeOutcome = await client.probeAccountBan(accessToken: "tok", projectId: "proj-1", availableModels: [])
        if case .banned(let info) = probeOutcome {
            XCTAssertEqual(info.code, "TOS_VIOLATION")
            XCTAssertEqual(info.appealURL, "https://antigravity.google.com/appeal")
        } else {
            XCTFail("Expected .banned after 404 fallback, got \(probeOutcome)")
        }
        XCTAssertEqual(seenProbeModels.withLock { $0 }, ["gemini-2.5-flash-lite", "gemini-3.1-flash-lite"])
    }

    func testQuotaServiceBatchRefreshDetectsBanAndRevocationAndBatchSaves() async throws {
        defer { MockHTTPProtocol.reset() }
        let dir = try makeTempDir()
        let store = try AccountStore(baseURL: dir)

        let healthy = sampleAccount(id: "acc-healthy", email: "healthy@gmail.com")
        let banned = sampleAccount(id: "acc-banned", email: "banned@gmail.com")
        var revoked = sampleAccount(id: "acc-revoked", email: "revoked@gmail.com")
        revoked.token.expiryTimestamp = 1 // force OAuth refresh

        try await store.saveAccountsBatch([healthy, banned, revoked])

        let summaryOK = Data("""
        {"groups":[{"displayName":"Gemini","buckets":[{"bucketId":"gemini-5h","window":"5h","remainingFraction":0.9,"resetTime":"2099-01-01T05:00:00Z"}]},{"displayName":"Claude","buckets":[{"bucketId":"claude-5h","window":"5h","remainingFraction":0.8,"resetTime":"2099-01-01T05:00:00Z"}]}]}
        """.utf8)
        let modelsOK = Data("""
        {"models":{"gemini-2.5-flash-lite":{"displayName":"Gemini 2.5 Flash Lite","quotaInfo":{"remainingFraction":0.9,"resetTime":"2099-01-01T05:00:00Z"}}}}
        """.utf8)
        let tos403 = Data("""
        {"error":{"message":"This service has been disabled in this account for violation of Terms of Service.","details":[{"reason":"TOS_VIOLATION","metadata":{"appeal_url":"https://antigravity.google.com/appeal"}}]}}
        """.utf8)

        let session = MockHTTPProtocol.install { req in
            let urlStr = req.url?.absoluteString ?? ""
            let auth = req.value(forHTTPHeaderField: "Authorization") ?? ""

            if urlStr.contains("oauth2.googleapis.com/token") {
                return (400, Data("{\"error\":\"invalid_grant\",\"error_description\":\"Token has been expired or revoked.\"}".utf8))
            }
            if urlStr.contains("retrieveUserQuotaSummary") {
                return (200, summaryOK)
            }
            if urlStr.contains("fetchAvailableModels") {
                return (200, modelsOK)
            }
            if urlStr.contains(":generateContent") {
                if auth.contains("acc-banned") {
                    return (403, tos403)
                }
                return (200, Data("{\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"ok\"}]}}]}".utf8))
            }
            return (200, Data("{}".utf8))
        }

        let service = QuotaService(
            store: store,
            oauthClient: OAuthClient(session: session),
            quotaClient: QuotaClient(session: session)
        )

        let progressivelyUpdated = Mutex<[String]>([])
        let summary = await service.refreshAllQuotas(
            accountIds: [healthy.id, banned.id, revoked.id],
            maxConcurrency: 12,
            banCheckPolicy: .always
        ) { acc in
            progressivelyUpdated.withLock { $0.append(acc.id) }
        }

        XCTAssertEqual(summary.succeeded, 3)
        XCTAssertEqual(Set(progressivelyUpdated.withLock { $0 }), Set([healthy.id, banned.id, revoked.id]))
        XCTAssertEqual(summary.newlyBannedAccounts.map(\.id), [banned.id])
        XCTAssertEqual(Set(summary.newlyRestrictedAccounts.map(\.id)), Set([banned.id, revoked.id]))

        // Reload from disk to confirm saveAccountsBatch persisted every account cleanly
        let persistedHealthy = try await store.loadAccount(id: healthy.id)
        let persistedBanned = try await store.loadAccount(id: banned.id)
        let persistedRevoked = try await store.loadAccount(id: revoked.id)

        XCTAssertFalse(persistedHealthy.banned)
        XCTAssertNotNil(persistedHealthy.banCheckedAt)
        XCTAssertTrue(persistedBanned.banned)
        XCTAssertEqual(persistedBanned.bannedCode, "TOS_VIOLATION")
        XCTAssertEqual(persistedBanned.banAppealUrl, "https://antigravity.google.com/appeal")
        XCTAssertNotNil(persistedBanned.banCheckedAt)
        XCTAssertTrue(persistedRevoked.disabled)
        XCTAssertTrue(persistedRevoked.isRestricted)
    }

    func testHostSwitchServiceBlocksRestrictedAndPreSwitchDetectsNewBan() async throws {
        defer { MockHTTPProtocol.reset() }
        let home = try makeTempDir()
        let storeDir = home.appendingPathComponent(".antigravity_manager_swift", isDirectory: true)
        let appStorage = home.appendingPathComponent("Library/Application Support/Antigravity/User/globalStorage", isDirectory: true)
        try FileManager.default.createDirectory(at: appStorage, withIntermediateDirectories: true)

        let dbURL = appStorage.appendingPathComponent("state.vscdb")
        let conn = try SQLiteConnection(path: dbURL.path, readOnly: false)
        try conn.execute("CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT)")

        let initial = sampleAccount(id: "initial", email: "existing@gmail.com")
        try SQLiteStateInjector.injectSQLiteState(dbPath: dbURL, account: initial)

        let store = try AccountStore(baseURL: storeDir)
        var alreadyBanned = sampleAccount(id: "already-banned", email: "already@gmail.com")
        alreadyBanned.banned = true
        alreadyBanned.bannedReason = "Violation of Terms of Service"

        let newlyBanned = sampleAccount(id: "newly-banned", email: "stealth@gmail.com")
        let healthy = sampleAccount(id: "healthy-target", email: "good@gmail.com")
        try await store.saveAccountsBatch([alreadyBanned, newlyBanned, healthy])

        let tos403 = Data("""
        {"error":{"message":"Violation of Terms of Service","details":[{"reason":"TOS_VIOLATION","metadata":{"appeal_url":"https://antigravity.google.com/appeal"}}]}}
        """.utf8)
        let session = MockHTTPProtocol.install { req in
            let auth = req.value(forHTTPHeaderField: "Authorization") ?? ""
            if auth.contains("newly-banned") {
                return (403, tos403)
            }
            return (200, Data("{\"candidates\":[]}".utf8))
        }

        let mockSystem = MockSystemEnvironment {
            $0.lsRespawnAfterPolls = 2
        }
        let switcher = HostSwitchService(
            store: store,
            system: mockSystem,
            oauthClient: OAuthClient(session: session),
            quotaClient: QuotaClient(session: session),
            homeDirectory: home,
            timing: fastTiming
        )

        // 1) Already-banned account is blocked immediately before touching host state
        do {
            _ = try await switcher.switchAccount(id: alreadyBanned.id, target: .app, forceRestart: false)
            XCTFail("Expected accountRestricted error for already-banned account")
        } catch let SwitchError.accountRestricted(email, _) {
            XCTAssertEqual(email, alreadyBanned.email)
        }
        XCTAssertEqual(SQLiteStateInjector.readActiveEmail(fromSQLite: dbURL), "existing@gmail.com")
        XCTAssertTrue(mockSystem.snapshot().terminatedPIDs.isEmpty)

        // 2) Unchecked account detected as banned during pre-switch probe is blocked AND persisted
        do {
            _ = try await switcher.switchAccount(id: newlyBanned.id, target: .app, forceRestart: false)
            XCTFail("Expected accountRestricted error after pre-switch ban probe")
        } catch let SwitchError.accountRestricted(email, _) {
            XCTAssertEqual(email, newlyBanned.email)
        }
        XCTAssertEqual(SQLiteStateInjector.readActiveEmail(fromSQLite: dbURL), "existing@gmail.com")
        XCTAssertTrue(mockSystem.snapshot().terminatedPIDs.isEmpty)
        let updatedNewlyBanned = try await store.loadAccount(id: newlyBanned.id)
        XCTAssertTrue(updatedNewlyBanned.banned)
        XCTAssertEqual(updatedNewlyBanned.bannedCode, "TOS_VIOLATION")

        // 3) Healthy unchecked account passes pre-switch probe, switches host, and stamps banCheckedAt
        let switched = try await switcher.switchAccount(id: healthy.id, target: .app, forceRestart: false)
        XCTAssertFalse(switched.banned)
        XCTAssertNotNil(switched.banCheckedAt)
        XCTAssertEqual(SQLiteStateInjector.readActiveEmail(fromSQLite: dbURL), healthy.email)
    }
}
