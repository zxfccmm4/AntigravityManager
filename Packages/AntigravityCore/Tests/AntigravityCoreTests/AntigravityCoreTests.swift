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

        XCTAssertEqual(
            QuotaParser.classifyBanProbeResponse(status: 403, body: "{\"error\":{\"message\":\"VALIDATION_REQUIRED: please verify your account\"}}"),
            .unknown
        )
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
            var terminatedPIDs: [[Int32]] = []
            var launchedApps: [String] = []
            var keychainWrites: [(service: String, account: String)] = []
            var lsLookupCount = 0
        }

        private let state = Mutex(State())

        func runCommand(_ executable: String, arguments: [String], stdin: String?) async -> ProcessExecutionResult {
            ProcessExecutionResult(exitCode: 0, stdout: "", stderr: "")
        }

        func findProcessPIDs(matchingPattern pattern: String) async -> [Int32] {
            if pattern.contains("language_server") {
                return state.withLock { st in
                    st.lsLookupCount += 1
                    return st.lsLookupCount == 1 ? [1001] : [2002]
                }
            }
            if pattern == "Antigravity.app" {
                return [500]
            }
            return []
        }

        func terminateProcesses(pids: [Int32], force: Bool) async {
            state.withLock { $0.terminatedPIDs.append(pids) }
        }

        func launchApplication(named appName: String) async -> Bool {
            state.withLock { $0.launchedApps.append(appName) }
            return true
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

    func testAsyncHotSwitchRestartsOnlyLanguageServerAndWritesState() async throws {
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

        let mockSystem = MockSystemEnvironment()
        let switcher = HostSwitchService(store: store, system: mockSystem, homeDirectory: home)
        _ = try await switcher.switchAccount(id: acc.id, target: .app, forceRestart: false)

        let sysState = mockSystem.snapshot()
        XCTAssertEqual(sysState.terminatedPIDs, [[1001]])
        XCTAssertTrue(sysState.launchedApps.isEmpty, "Hot switch should not relaunch full app when language_server respawns")
        XCTAssertEqual(sysState.keychainWrites.first?.service, "gemini")
        XCTAssertEqual(SQLiteStateInjector.readActiveEmail(fromSQLite: dbURL), "hot@gmail.com")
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
}
