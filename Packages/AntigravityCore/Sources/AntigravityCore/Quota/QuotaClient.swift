import Foundation

// MARK: - Hub Fingerprint

public struct HubFingerprint: Equatable, Sendable {
    public let version: String
    public let changelist: String
    public let userAgent: String
    public let source: String
    public let detectedPath: String?

    public static let baselineVersion = "2.33.0"
    public static let baselineCL = "1023160026"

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

// MARK: - Ban Probe Outcome

public struct AccountBanInfo: Equatable, Sendable {
    public let code: String
    public let message: String
    public let appealURL: String?

    public static func classifyUpstream(status: Int, body: String) -> AccountBanInfo? {
        guard status == 403 else { return nil }
        let lower = body.lowercased()

        // Validation challenges are not permanent TOS bans
        if lower.contains("validation_required") || lower.contains("validation_url")
            || lower.contains("verify your account") || lower.contains("further action is required") {
            return nil
        }

        let banCodes = [
            "tos_violation", "terms_of_service_violation", "policy_violation",
            "abuse_detected", "account_suspended", "account_banned",
            "user_disabled", "account_disabled"
        ]
        let banPhrases = [
            "violation of terms of service", "violation of the terms of service",
            "service has been disabled in this account", "account has been suspended",
            "account is suspended", "account has been disabled"
        ]

        let matchedCode = banCodes.first(where: { lower.contains($0) })
        let matchedPhrase = banPhrases.contains(where: { lower.contains($0) })
        guard matchedCode != nil || matchedPhrase else { return nil }

        var message = String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        var code = matchedCode?.uppercased() ?? "TOS_VIOLATION"
        var appealURL: String?

        if let data = body.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let errObj = (root["error"] as? [String: Any]) ?? root
            if let m = errObj["message"] as? String, !m.isEmpty {
                message = m
            }
            if let details = errObj["details"] as? [[String: Any]] {
                for detail in details {
                    if let reason = detail["reason"] as? String, !reason.isEmpty {
                        code = reason
                    }
                    if let meta = detail["metadata"] as? [String: Any],
                       let url = meta["appeal_url"] as? String {
                        appealURL = url
                    }
                }
            }
        }

        return AccountBanInfo(code: code, message: message, appealURL: appealURL)
    }
}

public enum BanProbeOutcome: Equatable, Sendable {
    case banned(AccountBanInfo)
    case notBanned
    case unknown
}

public enum QuotaFetchResult: Sendable {
    case success(QuotaSummary)
    case needDisable(reason: String, isForbidden: Bool, validationURL: String?)
    case transientError(String)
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
        "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:fetchAvailableModels"
    ]

    private static let quotaSummaryEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary",
        "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:retrieveUserQuotaSummary"
    ]

    private static let banProbeEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:generateContent",
        "https://cloudcode-pa.googleapis.com/v1internal:generateContent"
    ]

    private let session: URLSession
    public let fingerprint: HubFingerprint

    public init(session: URLSession = .shared, fingerprint: HubFingerprint = .detectLocal()) {
        self.session = session
        self.fingerprint = fingerprint
    }

    public func fetchProjectAndTier(accessToken: String) async -> (projectId: String?, tier: String?, rawTier: String?) {
        let payload: [String: Any] = ["metadata": ["ideType": "ANTIGRAVITY"]]
        for endpoint in Self.loadProjectEndpoints {
            if let (status, data) = await postJSON(endpoint: endpoint, accessToken: accessToken, body: payload),
               (200..<300).contains(status),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let pid = obj["cloudaicompanionProject"] as? String
                let rawTier = ((obj["paidTier"] as? [String: Any])?["id"] as? String)
                    ?? ((obj["currentTier"] as? [String: Any])?["id"] as? String)
                let normalized = rawTier.map { SubscriptionTier.from(raw: $0).rawValue }
                return (pid, normalized, rawTier)
            }
        }
        return (nil, nil, nil)
    }

    public func fetchQuotaSafe(accessToken: String, projectId: String?) async -> QuotaFetchResult {
        let payload: [String: Any] = projectId.map { ["project": $0] } ?? [:]

        async let summaryReq = postFirstOK(endpoints: Self.quotaSummaryEndpoints, accessToken: accessToken, body: payload)
        async let modelsReq = postFirstOK(endpoints: Self.fetchModelsEndpoints, accessToken: accessToken, body: payload)

        let (summaryRes, modelsRes) = await (summaryReq, modelsReq)
        if summaryRes.json != nil || modelsRes.json != nil {
            let merged = Self.mergeQuotaResponses(summaryJSON: summaryRes.json, modelsJSON: modelsRes.json)
            return .success(merged)
        }

        let status = summaryRes.status != 0 ? summaryRes.status : modelsRes.status
        let errBody = !summaryRes.errorBody.isEmpty ? summaryRes.errorBody : modelsRes.errorBody
        let netErr = summaryRes.networkError ?? modelsRes.networkError

        if status == 401 {
            return .needDisable(reason: "Token 已过期或被撤销 (401)", isForbidden: false, validationURL: nil)
        }
        if status == 403 {
            let lower = errBody.lowercased()
            if lower.contains("validation_required") || lower.contains("verify your account") {
                let validationURL = Self.extractFirstURL(from: errBody)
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

    public func probeAccountBan(accessToken: String, projectId: String?) async -> BanProbeOutcome {
        let requestPayload: [String: Any] = [
            "project": projectId ?? "aicode-consumers",
            "model": "gemini-3.8-flash-low",
            "request": [
                "contents": [["role": "user", "parts": [["text": "hi"]]]],
                "systemInstruction": ["role": "user", "parts": [["text": "You are Antigravity."]]],
                "generationConfig": ["maxOutputTokens": 1]
            ]
        ]

        for endpoint in Self.banProbeEndpoints {
            guard let (status, data) = await postJSON(endpoint: endpoint, accessToken: accessToken, body: requestPayload) else {
                continue
            }
            let text = String(data: data, encoding: .utf8) ?? ""
            let outcome = Self.classifyBanProbeResponse(status: status, body: text)
            if outcome != .unknown {
                return outcome
            }
        }
        return .unknown
    }

    public static func classifyBanProbeResponse(status: Int, body: String) -> BanProbeOutcome {
        if (200..<300).contains(status) {
            return body.contains("\"candidates\"") ? .notBanned : .unknown
        }
        if let info = AccountBanInfo.classifyUpstream(status: status, body: body) {
            return .banned(info)
        }
        return .unknown
    }

    // MARK: - Response Parsing & Merging

    public static func mergeQuotaResponses(summaryJSON: [String: Any]?, modelsJSON: [String: Any]?) -> QuotaSummary {
        var combined = summaryJSON.map(parseSingleQuotaJSON) ?? QuotaSummary()
        if let modelsJSON {
            let fromModels = parseSingleQuotaJSON(modelsJSON)
            if combined.models.isEmpty && !fromModels.models.isEmpty {
                combined.models = fromModels.models
            }
            if combined.quotaGroups == nil && fromModels.quotaGroups != nil {
                combined.quotaGroups = fromModels.quotaGroups
            }
            if combined.subscriptionTier == nil {
                combined.subscriptionTier = fromModels.subscriptionTier
            }
            if combined.geminiPercentage == nil {
                combined.geminiPercentage = fromModels.geminiPercentage
            }
            if combined.claudePercentage == nil {
                combined.claudePercentage = fromModels.claudePercentage
            }
        }

        // Backfill missing 5h bucket reset times from model-level reset times
        if var groups = combined.quotaGroups {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoPlain = ISO8601DateFormatter()
            isoPlain.formatOptions = [.withInternetDateTime]

            for gi in groups.indices {
                let gName = groups[gi].displayName.lowercased()
                let gDesc = (groups[gi].description ?? "").lowercased()
                let isClaude = gName.contains("claude") || gDesc.contains("claude") || gName.contains("3p") || gDesc.contains("3p")
                let isGemini = (gName.contains("gemini") || gDesc.contains("gemini")) && !gName.contains("argon")

                for bi in groups[gi].buckets.indices {
                    if groups[gi].buckets[bi].observedAt == nil {
                        groups[gi].buckets[bi].observedAt = nowMs
                    }
                    if groups[gi].buckets[bi].isFiveHourWindow && groups[gi].buckets[bi].resetTime.trimmingCharacters(in: .whitespaces).isEmpty {
                        if let rst = combined.models.compactMap({ model -> String? in
                            let lower = model.name.lowercased()
                            let matches = (isClaude && (lower.contains("claude") || lower.contains("gpt")))
                                || (isGemini && lower.contains("gemini"))
                            guard matches, let reset = model.resetTime?.trimmingCharacters(in: .whitespaces), !reset.isEmpty else {
                                return nil
                            }
                            if let dt = isoFrac.date(from: reset) ?? isoPlain.date(from: reset) {
                                let diff = dt.timeIntervalSinceNow
                                if diff > 0 && diff <= 24 * 3600 {
                                    return reset
                                }
                            }
                            return nil
                        }).first {
                            groups[gi].buckets[bi].resetTime = rst
                        }
                    }
                }
            }
            combined.quotaGroups = groups
        }

        // Recompute authoritative percentages from quota_groups
        if combined.quotaGroups != nil {
            combined.geminiPercentage = combined.effectiveGeminiPercentage
            combined.claudePercentage = combined.effectiveClaudePercentage
        }
        combined.lastUpdated = Int64(Date().timeIntervalSince1970)
        return combined
    }

    public static func parseSingleQuotaJSON(_ json: [String: Any]) -> QuotaSummary {
        var models: [ModelQuota] = []
        var geminiPct: Double?
        var claudePct: Double?

        if let arr = json["models"] as? [[String: Any]] {
            for item in arr {
                let name = item["name"] as? String ?? ""
                let pct = item["percentage"] as? Double ?? Double(item["percentage"] as? Int ?? 0)
                let reset = (item["resetTime"] as? String) ?? (item["reset_time"] as? String)
                let display = (item["displayName"] as? String) ?? (item["display_name"] as? String)
                let lower = name.lowercased()
                if lower.contains("claude") { claudePct = max(claudePct ?? pct, pct) }
                else if lower.contains("gemini") { geminiPct = max(geminiPct ?? pct, pct) }
                models.append(ModelQuota(name: name, percentage: pct, resetTime: reset, displayName: display))
            }
        } else if let dict = json["models"] as? [String: [String: Any]] {
            for (modelId, item) in dict {
                let display = item["displayName"] as? String
                var pct = 100.0
                var reset: String?
                if let qinfo = item["quotaInfo"] as? [String: Any] {
                    if let frac = qinfo["remainingFraction"] as? Double {
                        pct = (frac * 100.0).rounded()
                    }
                    reset = qinfo["resetTime"] as? String
                }
                let lower = modelId.lowercased()
                if lower.contains("claude") { claudePct = max(claudePct ?? pct, pct) }
                else if lower.contains("gemini") { geminiPct = max(geminiPct ?? pct, pct) }
                models.append(ModelQuota(name: modelId, percentage: pct, resetTime: reset, displayName: display))
            }
            models.sort { $0.name < $1.name }
        }

        let subTier = (json["subscriptionTier"] as? String) ?? (json["subscription_tier"] as? String)
        let rawGroups = (json["groups"] as? [[String: Any]])
            ?? (json["quotaGroups"] as? [[String: Any]])
            ?? (json["quota_groups"] as? [[String: Any]])

        var groups: [QuotaGroup]?
        if let rawGroups, !rawGroups.isEmpty {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            groups = rawGroups.map { g in
                let rawBuckets = g["buckets"] as? [[String: Any]] ?? []
                let buckets: [QuotaBucket] = rawBuckets.map { b in
                    QuotaBucket(
                        bucketId: (b["bucketId"] as? String) ?? (b["bucket_id"] as? String) ?? "",
                        window: (b["window"] as? String) ?? "",
                        remainingFraction: (b["remainingFraction"] as? Double) ?? (b["remaining_fraction"] as? Double) ?? 0,
                        resetTime: (b["resetTime"] as? String) ?? (b["reset_time"] as? String) ?? "",
                        observedAt: (b["observedAt"] as? Int64) ?? (b["observed_at"] as? Int64) ?? nowMs,
                        displayName: (b["displayName"] as? String) ?? (b["display_name"] as? String),
                        description: b["description"] as? String
                    )
                }
                return QuotaGroup(
                    displayName: (g["displayName"] as? String) ?? (g["display_name"] as? String) ?? "",
                    description: g["description"] as? String,
                    buckets: buckets
                )
            }
        }

        return QuotaSummary(
            geminiPercentage: geminiPct,
            claudePercentage: claudePct,
            subscriptionTier: subTier,
            rawTier: subTier,
            isForbidden: false,
            forbiddenReason: nil,
            quotaGroups: groups,
            models: models,
            lastUpdated: Int64(Date().timeIntervalSince1970)
        )
    }

    // MARK: - HTTP Helpers

    private struct EndpointOutcome {
        let json: [String: Any]?
        let status: Int
        let errorBody: String
        let networkError: String?
    }

    private func postFirstOK(endpoints: [String], accessToken: String, body: [String: Any]) async -> EndpointOutcome {
        var lastStatus = 0
        var lastErrBody = ""
        var lastNetErr: String?

        for endpoint in endpoints {
            guard let url = URL(string: endpoint) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue(fingerprint.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)

            do {
                let (data, response) = try await session.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                lastStatus = status
                if (200..<300).contains(status),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    return EndpointOutcome(json: obj, status: status, errorBody: "", networkError: nil)
                } else {
                    lastErrBody = String(data: data, encoding: .utf8) ?? ""
                }
            } catch {
                lastNetErr = error.localizedDescription
            }
        }
        return EndpointOutcome(json: nil, status: lastStatus, errorBody: lastErrBody, networkError: lastNetErr)
    }

    private func postJSON(endpoint: String, accessToken: String, body: [String: Any]) async -> (Int, Data)? {
        guard let url = URL(string: endpoint) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(fingerprint.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse else {
            return nil
        }
        return (http.statusCode, data)
    }

    private static func extractFirstURL(from text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url?.absoluteString
    }
}
