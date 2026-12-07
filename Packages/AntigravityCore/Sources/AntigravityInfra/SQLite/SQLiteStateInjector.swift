import AntigravityDomain
import Foundation

/// Encapsulates Antigravity `state.vscdb` Protobuf/JSON injection & extraction
/// without exposing non-Sendable SQLite handles across concurrency domains.
public enum SQLiteStateInjector: Sendable {
    public static func injectSQLiteState(dbPath: URL, account: Account) throws {
        let conn = try SQLiteConnection(path: dbPath.path, readOnly: false, busyTimeoutMs: 3000)
        try conn.execute("BEGIN IMMEDIATE")
        do {
            try injectSQLiteStateStatements(conn: conn, account: account)
            try conn.execute("COMMIT")
        } catch {
            try? conn.execute("ROLLBACK")
            throw error
        }
    }

    private static func injectSQLiteStateStatements(conn: SQLiteConnection, account: Account) throws {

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
}
