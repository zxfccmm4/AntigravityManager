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

public enum BanProbeOutcome: Equatable, Hashable, Sendable {
    case banned(AccountBanInfo)
    case notBanned
    case unknown
}

public enum QuotaFetchResult: Sendable {
    case success(QuotaSummary)
    case needDisable(reason: String, isForbidden: Bool, validationURL: String?)
    case transientError(String)
}

// MARK: - Pure Quota Response Parser & Merger

public enum QuotaParser: Sendable {
    public static func classifyBanProbeResponse(status: Int, body: String) -> BanProbeOutcome {
        if (200..<300).contains(status) {
            return body.contains("\"candidates\"") ? .notBanned : .unknown
        }
        if let info = AccountBanInfo.classifyUpstream(status: status, body: body) {
            return .banned(info)
        }
        return .unknown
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

    public static func extractFirstURL(from text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url?.absoluteString
    }
}
