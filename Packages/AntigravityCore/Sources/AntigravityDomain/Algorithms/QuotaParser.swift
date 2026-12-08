import Foundation

// MARK: - Ban Probe Outcome & Quota Result

public struct AccountBanInfo: Equatable, Hashable, Sendable {
    public let code: String
    public let message: String
    public let appealURL: String?

    public init(code: String, message: String, appealURL: String? = nil) {
        self.code = code
        self.message = message
        self.appealURL = appealURL
    }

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
            "user_disabled", "account_disabled", "consumer_suspended"
        ]
        let banPhrases = [
            "violation of terms of service", "violation of the terms of service",
            "service has been disabled in this account", "account has been suspended",
            "account is suspended", "account has been disabled",
            "access has been revoked", "submit an appeal"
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

public enum BanProbeOutcome: Equatable, Hashable, Sendable {
    case banned(AccountBanInfo)
    case validationRequired(url: String?, message: String)
    case forbidden(code: String, message: String)
    case unauthorized
    case notBanned
    case unknown
}

public enum QuotaFetchResult: Sendable {
    case success(QuotaSummary)
    case unauthorized
    case banned(AccountBanInfo)
    case needDisable(reason: String, isForbidden: Bool, validationURL: String?)
    case transientError(String)
}

// MARK: - Pure Quota Response Parser & Merger

public enum QuotaParser: Sendable {
    public static func classifyBanProbeResponse(status: Int, body: String) -> BanProbeOutcome {
        if (200..<300).contains(status) {
            return body.contains("\"candidates\"") ? .notBanned : .unknown
        }
        // Rate limit / quota exhaustion is evaluated after account auth & TOS checks,
        // so HTTP 429 confirms the account is NOT banned.
        if status == 429 {
            return .notBanned
        }
        if status == 401 {
            return .unauthorized
        }
        if status == 403 {
            if let info = AccountBanInfo.classifyUpstream(status: status, body: body) {
                return .banned(info)
            }
            let lower = body.lowercased()
            if lower.contains("validation_required") || lower.contains("validation_url")
                || lower.contains("verify your account") || lower.contains("further action is required") {
                return .validationRequired(
                    url: extractFirstURL(from: body),
                    message: "账号需要人机验证 (403)"
                )
            }
            if body.contains("UNSUPPORTED_LOCATION") {
                return .forbidden(code: "UNSUPPORTED_LOCATION", message: "当前地区不支持 Gemini Code Assist (403)")
            }
            if body.contains("SUBSCRIPTION_REQUIRED") {
                return .forbidden(code: "SUBSCRIPTION_REQUIRED", message: "账号缺少有效订阅或计费权限 (403)")
            }
            if lower.contains("permission_denied") {
                let msg = extractErrorMessage(from: body) ?? "Google 账号拒绝访问 (403)"
                return .forbidden(code: "PERMISSION_DENIED", message: msg)
            }
        }
        return .unknown
    }

    public static func extractErrorMessage(from body: String) -> String? {
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let errObj = (root["error"] as? [String: Any]) ?? root
        if let msg = errObj["message"] as? String, !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return msg.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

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
                    // Only backfill 5h resetTime from models when the bucket has actually been consumed (< 99.9%).
                    if groups[gi].buckets[bi].isFiveHourWindow,
                       groups[gi].buckets[bi].percentage < 99.9,
                       groups[gi].buckets[bi].resetTime.trimmingCharacters(in: .whitespaces).isEmpty {
                        if let rst = combined.models.compactMap({ model -> String? in
                            let lower = model.name.lowercased()
                            let matches = (isClaude && (lower.contains("claude") || lower.contains("gpt")))
                                || (isGemini && lower.contains("gemini") && !lower.hasPrefix("tab_"))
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

        if combined.quotaGroups != nil {
            combined.geminiPercentage = combined.effectiveGeminiPercentage
            combined.claudePercentage = combined.effectiveClaudePercentage
        }
        combined.lastUpdated = Int64(Date().timeIntervalSince1970)
        return combined
    }

    private static func parseDouble(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String, let d = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return d
        }
        return nil
    }

    private static func parseInt64(_ raw: Any?) -> Int64? {
        if let i = raw as? Int64 { return i }
        if let i = raw as? Int { return Int64(i) }
        if let n = raw as? NSNumber { return n.int64Value }
        if let s = raw as? String, let i = Int64(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return i
        }
        return nil
    }

    public static func parseSingleQuotaJSON(_ json: [String: Any]) -> QuotaSummary {
        var models: [ModelQuota] = []
        var geminiPct: Double?
        var claudePct: Double?

        if let arr = json["models"] as? [[String: Any]] {
            for item in arr {
                let name = item["name"] as? String ?? ""
                let pct = min(max(parseDouble(item["percentage"]) ?? 0, 0), 100)
                let reset = (item["resetTime"] as? String) ?? (item["reset_time"] as? String)
                let display = (item["displayName"] as? String) ?? (item["display_name"] as? String)
                let lower = name.lowercased()
                if !lower.hasPrefix("tab_") {
                    if lower.contains("claude") || lower.contains("gpt") {
                        claudePct = min(claudePct ?? pct, pct)
                    } else if lower.contains("gemini") {
                        geminiPct = min(geminiPct ?? pct, pct)
                    }
                }
                models.append(ModelQuota(name: name, percentage: pct, resetTime: reset, displayName: display))
            }
        } else if let dict = json["models"] as? [String: [String: Any]] {
            for (modelId, item) in dict {
                let display = item["displayName"] as? String
                let lower = modelId.lowercased()
                let isInternalUnmetered = lower.hasPrefix("tab_")
                var pct = 100.0
                var reset: String?
                var hasQuotaSignal = false

                if let qinfo = item["quotaInfo"] as? [String: Any] {
                    reset = (qinfo["resetTime"] as? String) ?? (qinfo["reset_time"] as? String)
                    if let frac = parseDouble(qinfo["remainingFraction"] ?? qinfo["remaining_fraction"]) {
                        pct = min(max(frac * 100.0, 0.0), 100.0)
                        hasQuotaSignal = true
                    } else if let reset, !reset.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        // Proto3 JSON omits remainingFraction when it equals 0.0 (exhausted model).
                        pct = 0.0
                        hasQuotaSignal = true
                    }
                }

                if hasQuotaSignal && !isInternalUnmetered {
                    if lower.contains("claude") || lower.contains("gpt") {
                        claudePct = min(claudePct ?? pct, pct)
                    } else if lower.contains("gemini") {
                        geminiPct = min(geminiPct ?? pct, pct)
                    }
                }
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
                    let rawFrac = parseDouble(b["remainingFraction"] ?? b["remaining_fraction"]) ?? 0.0
                    let clampedFrac = min(max(rawFrac, 0.0), 1.0)
                    return QuotaBucket(
                        bucketId: (b["bucketId"] as? String) ?? (b["bucket_id"] as? String) ?? "",
                        window: (b["window"] as? String) ?? "",
                        remainingFraction: clampedFrac,
                        resetTime: (b["resetTime"] as? String) ?? (b["reset_time"] as? String) ?? "",
                        observedAt: parseInt64(b["observedAt"] ?? b["observed_at"]) ?? nowMs,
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

    public static func extractFirstURL(from text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url?.absoluteString
    }
}
