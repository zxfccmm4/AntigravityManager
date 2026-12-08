import AntigravityDomain
import Foundation

// MARK: - Hub Fingerprint

public struct HubFingerprint: Equatable, Hashable, Sendable {
    public let version: String
    public let changelist: String
    public let userAgent: String
    public let source: String
    public let detectedPath: String?

    public static let baselineVersion = "2.33.0"
    public static let baselineCL = "1023160026"

    public init(version: String, changelist: String, userAgent: String, source: String, detectedPath: String?) {
        self.version = version
        self.changelist = changelist
        self.userAgent = userAgent
        self.source = source
        self.detectedPath = detectedPath
    }

    public static func buildUserAgent(version: String, changelist: String) -> String {
        "antigravity/hub/\(version) (aidev_client; os_type=windows; arch=amd64; cl=\(changelist))"
    }

    public static func detectLocal() -> HubFingerprint {
        let candidates = [
            "/Applications/Antigravity.app",
            UserEnvironment.homeDirectoryURL.appendingPathComponent("Applications/Antigravity.app").path
        ]

        for appPath in candidates {
            let plistPath = "\(appPath)/Contents/Info.plist"
            guard let plist = NSDictionary(contentsOfFile: plistPath),
                  let version = plist["CFBundleShortVersionString"] as? String,
                  isAcceptableHubVersion(version) else {
                continue
            }

            let lsPath = "\(appPath)/Contents/Resources/bin/language_server"
            if let cl = extractChangelist(fromBinaryPath: lsPath) {
                return HubFingerprint(
                    version: version,
                    changelist: cl,
                    userAgent: buildUserAgent(version: version, changelist: cl),
                    source: "local",
                    detectedPath: lsPath
                )
            }
        }

        return HubFingerprint(
            version: baselineVersion,
            changelist: baselineCL,
            userAgent: buildUserAgent(version: baselineVersion, changelist: baselineCL),
            source: "baseline",
            detectedPath: nil
        )
    }

    public static func isAcceptableHubVersion(_ version: String) -> Bool {
        let parts = version.split(separator: ".")
        return parts.count == 3 && parts[0] == "2" && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }

    private static func extractChangelist(fromBinaryPath path: String) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }

        let needle = Data("changelist ".utf8)
        let chunkSize = 4 * 1024 * 1024
        var carry = Data()

        while true {
            guard let chunk = try? handle.read(upToCount: chunkSize), !chunk.isEmpty else {
                break
            }
            var buffer = carry
            buffer.append(chunk)

            var searchStart = buffer.startIndex
            while let range = buffer.range(of: needle, in: searchStart..<buffer.endIndex) {
                var idx = range.upperBound
                var digits = ""
                while idx < buffer.endIndex {
                    let b = buffer[idx]
                    if b >= 48 && b <= 57 {
                        digits.append(Character(UnicodeScalar(b)))
                        idx = buffer.index(after: idx)
                    } else {
                        break
                    }
                }
                if digits.count >= 8 && digits.count <= 12 {
                    return digits
                }
                searchStart = range.upperBound
            }

            if chunk.count < chunkSize { break }
            let overlap = min(128, buffer.count)
            carry = buffer.suffix(overlap)
        }
        return nil
    }
}

// MARK: - Shared High-Throughput Network Session

public enum AntigravityURLSession: Sendable {
    public static let shared: URLSession = makeDefault()

    public static func makeDefault() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpMaximumConnectionsPerHost = 24
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }
}

// MARK: - Quota Client

public final class QuotaClient: Sendable {
    private static let loadProjectEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:loadCodeAssist",
        "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:loadCodeAssist",
        "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist"
    ]

    private static let fetchModelsEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:fetchAvailableModels",
        "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:fetchAvailableModels",
        "https://cloudcode-pa.googleapis.com/v1internal:fetchAvailableModels"
    ]

    private static let quotaSummaryEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary",
        "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:retrieveUserQuotaSummary",
        "https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary"
    ]

    private static let banProbeEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:generateContent",
        "https://cloudcode-pa.googleapis.com/v1internal:generateContent"
    ]

    public static let preferredBanProbeModels = [
        "gemini-2.5-flash-lite",
        "gemini-3.1-flash-lite",
        "gemini-3.5-flash-lite",
        "gemini-2.5-flash",
        "gemini-3-flash"
    ]

    private let session: URLSession
    public let fingerprint: HubFingerprint

    public init(session: URLSession = AntigravityURLSession.shared, fingerprint: HubFingerprint = .detectLocal()) {
        self.session = session
        self.fingerprint = fingerprint
    }

    public func fetchProjectAndTier(accessToken: String) async -> (projectId: String?, tier: String?, rawTier: String?) {
        let bodyData = try? JSONSerialization.data(withJSONObject: ["metadata": ["ideType": "ANTIGRAVITY"]])
        for endpoint in Self.loadProjectEndpoints {
            guard let (status, data) = await postRawJSON(endpoint: endpoint, accessToken: accessToken, bodyData: bodyData, timeout: 10) else {
                continue
            }
            if (200..<300).contains(status),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let pid = obj["cloudaicompanionProject"] as? String
                let rawTier = ((obj["paidTier"] as? [String: Any])?["id"] as? String)
                    ?? ((obj["currentTier"] as? [String: Any])?["id"] as? String)
                let normalized = rawTier.map { SubscriptionTier.from(raw: $0).rawValue }
                return (pid, normalized, rawTier)
            }
            // Auth/permission failures are definitive; do not waste extra round-trips on fallback hosts.
            if status == 401 || status == 403 {
                return (nil, nil, nil)
            }
        }
        return (nil, nil, nil)
    }

    public func fetchQuotaSafe(
        accessToken: String,
        projectId: String?,
        includeModels: Bool = true
    ) async -> QuotaFetchResult {
        let payload: [String: Any] = projectId.map { ["project": $0] } ?? [:]
        let bodyData = try? JSONSerialization.data(withJSONObject: payload)

        var summaryRes: EndpointOutcome
        var modelsRes: EndpointOutcome

        if includeModels {
            async let summaryReq = postFirstOK(endpoints: Self.quotaSummaryEndpoints, accessToken: accessToken, bodyData: bodyData)
            async let modelsReq = postFirstOK(endpoints: Self.fetchModelsEndpoints, accessToken: accessToken, bodyData: bodyData)
            (summaryRes, modelsRes) = await (summaryReq, modelsReq)
        } else {
            summaryRes = await postFirstOK(endpoints: Self.quotaSummaryEndpoints, accessToken: accessToken, bodyData: bodyData)
            modelsRes = EndpointOutcome(data: nil, status: 0, errorBody: "", networkError: nil)
        }

        var summaryJSON = summaryRes.data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        var modelsJSON = modelsRes.data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }

        // In fast summary-only mode, fall back to fetchAvailableModels only if summary failed transiently
        // or if a consumed 5h bucket is missing its reset time.
        if !includeModels {
            let needsModelsBackfill: Bool = {
                guard let summaryJSON else {
                    return summaryRes.status != 401 && summaryRes.status != 403
                }
                let parsed = QuotaParser.parseSingleQuotaJSON(summaryJSON)
                return (parsed.quotaGroups ?? []).contains { group in
                    group.buckets.contains { bucket in
                        bucket.isFiveHourWindow
                            && bucket.percentage < 99.9
                            && bucket.resetTime.trimmingCharacters(in: .whitespaces).isEmpty
                    }
                }
            }()
            if needsModelsBackfill {
                modelsRes = await postFirstOK(endpoints: Self.fetchModelsEndpoints, accessToken: accessToken, bodyData: bodyData)
                modelsJSON = modelsRes.data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            }
        }

        // If retrieveUserQuotaSummary failed transiently while fetchAvailableModels succeeded,
        // retry retrieveUserQuotaSummary once so 5h/weekly quota groups aren't silently dropped.
        if summaryJSON == nil, modelsJSON != nil, summaryRes.status != 401, summaryRes.status != 403 {
            try? await Task.sleep(for: .milliseconds(250))
            summaryRes = await postFirstOK(endpoints: Self.quotaSummaryEndpoints, accessToken: accessToken, bodyData: bodyData)
            summaryJSON = summaryRes.data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }

        if summaryJSON != nil || modelsJSON != nil {
            let merged = QuotaParser.mergeQuotaResponses(summaryJSON: summaryJSON, modelsJSON: modelsJSON)
            return .success(merged)
        }

        let status = summaryRes.status != 0 ? summaryRes.status : modelsRes.status
        let errBody = !summaryRes.errorBody.isEmpty ? summaryRes.errorBody : modelsRes.errorBody
        let netErr = summaryRes.networkError ?? modelsRes.networkError

        if status == 401 {
            return .unauthorized
        }
        if status == 403 {
            if let banInfo = AccountBanInfo.classifyUpstream(status: 403, body: errBody) {
                return .banned(banInfo)
            }
            let lower = errBody.lowercased()
            if lower.contains("validation_required") || lower.contains("verify your account") {
                let validationURL = QuotaParser.extractFirstURL(from: errBody)
                return .needDisable(reason: "账号需要人机验证 (403)", isForbidden: false, validationURL: validationURL)
            }
            if errBody.contains("UNSUPPORTED_LOCATION") {
                return .needDisable(reason: "当前地区不支持 Gemini Code Assist (403)", isForbidden: true, validationURL: nil)
            }
            if errBody.contains("SUBSCRIPTION_REQUIRED") {
                return .needDisable(reason: "账号缺少有效订阅或计费权限 (403)", isForbidden: true, validationURL: nil)
            }
            return .needDisable(reason: "Google 账号拒绝访问 (403)", isForbidden: true, validationURL: nil)
        }

        if let netErr {
            return .transientError(netErr)
        }
        return .transientError("配额查询失败 (HTTP \(status)): \(errBody.prefix(200))")
    }

    public static func selectProbeModels(from availableModels: [String]) -> [String] {
        let availableSet = Set(availableModels.map { $0.lowercased() })
        var ordered: [String] = []
        for preferred in preferredBanProbeModels {
            if availableSet.contains(preferred.lowercased()) {
                ordered.append(preferred)
            }
        }
        for preferred in preferredBanProbeModels where !ordered.contains(preferred) {
            ordered.append(preferred)
        }
        return Array(ordered.prefix(2))
    }

    public func probeAccountBan(
        accessToken: String,
        projectId: String?,
        availableModels: [String] = [],
        timeout: TimeInterval = 8
    ) async -> BanProbeOutcome {
        let candidateModels = Self.selectProbeModels(from: availableModels)

        for endpoint in Self.banProbeEndpoints {
            var hitNetworkOrServerFailure = false
            for model in candidateModels {
                let requestPayload: [String: Any] = [
                    "project": projectId ?? "aicode-consumers",
                    "model": model,
                    "request": [
                        "contents": [["role": "user", "parts": [["text": "hi"]]]],
                        "generationConfig": ["maxOutputTokens": 1]
                    ]
                ]
                let bodyData = try? JSONSerialization.data(withJSONObject: requestPayload)

                guard let (status, data) = await postRawJSON(
                    endpoint: endpoint,
                    accessToken: accessToken,
                    bodyData: bodyData,
                    timeout: timeout
                ) else {
                    hitNetworkOrServerFailure = true
                    break
                }

                let text = String(data: data, encoding: .utf8) ?? ""
                let outcome = QuotaParser.classifyBanProbeResponse(status: status, body: text)
                if outcome != .unknown {
                    return outcome
                }

                // HTTP 404 means this model ID was retired/unavailable on this endpoint; try fallback model.
                if status == 404 {
                    continue
                }
                if status >= 500 {
                    hitNetworkOrServerFailure = true
                    break
                }
                // Any other 4xx (e.g. 400) won't improve by retrying another model on the same endpoint.
                break
            }
            if !hitNetworkOrServerFailure {
                // Endpoint responded cleanly without 5xx/network error; avoid redundant fallback call.
                break
            }
        }
        return .unknown
    }

    // MARK: - HTTP Helpers

    private struct EndpointOutcome: Sendable {
        let data: Data?
        let status: Int
        let errorBody: String
        let networkError: String?
    }

    private func postFirstOK(
        endpoints: [String],
        accessToken: String,
        bodyData: Data?,
        timeout: TimeInterval = 10
    ) async -> EndpointOutcome {
        var lastStatus = 0
        var lastErrBody = ""
        var lastNetErr: String?

        for endpoint in endpoints {
            guard let url = URL(string: endpoint) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = timeout
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue(fingerprint.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = bodyData

            do {
                let (data, response) = try await session.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                lastStatus = status
                if (200..<300).contains(status),
                   (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) != nil {
                    return EndpointOutcome(data: data, status: status, errorBody: "", networkError: nil)
                } else {
                    lastErrBody = String(data: data, encoding: .utf8) ?? ""
                    // Short-circuit immediately on definitive auth/permission errors instead of
                    // wasting sequential round-trips on sandbox/secondary hosts.
                    if status == 401 || status == 403 {
                        return EndpointOutcome(data: nil, status: status, errorBody: lastErrBody, networkError: nil)
                    }
                }
            } catch {
                lastNetErr = error.localizedDescription
            }
        }
        return EndpointOutcome(data: nil, status: lastStatus, errorBody: lastErrBody, networkError: lastNetErr)
    }

    private func postRawJSON(
        endpoint: String,
        accessToken: String,
        bodyData: Data?,
        timeout: TimeInterval = 10
    ) async -> (Int, Data)? {
        guard let url = URL(string: endpoint) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(fingerprint.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = bodyData

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse else {
            return nil
        }
        return (http.statusCode, data)
    }
}
