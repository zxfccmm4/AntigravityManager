import Foundation

public enum TelemetryParser: Sendable {
    public static func parseTranscriptJSONL(
        _ content: String,
        conversationId: String,
        workspaceName: String = "Workspace"
    ) -> (turns: [TelemetryTurn], toolCalls: [TelemetryToolCallEvent]) {
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var currentModel = "Gemini 3.8 Flash High"
        var prevTsMs: Int64 = 0
        var turns: [TelemetryTurn] = []
        var toolCalls: [TelemetryToolCallEvent] = []
        var pendingTurn: (turnIndex: Int, expectedTools: Int, matchedGenerics: Int)?

        for rawLine in content.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            let stepType = obj["type"] as? String
            let source = obj["source"] as? String
            let status = obj["status"] as? String
            let stepIndex = (obj["step_index"] as? NSNumber)?.uint64Value ?? UInt64(turns.count)

            if stepType == "USER_INPUT", let text = obj["content"] as? String,
               let extracted = extractModelSelection(from: text) {
                currentModel = extracted
            }

            var explicitTsMs: Int64?
            var parsedDate: Date?
            if let createdStr = obj["created_at"] as? String {
                if let d = isoFrac.date(from: createdStr) ?? isoPlain.date(from: createdStr) {
                    parsedDate = d
                    explicitTsMs = Int64(d.timeIntervalSince1970 * 1000)
                }
            }
            let stepTsMs = explicitTsMs ?? prevTsMs

            if let pending = pendingTurn {
                let isModelGeneric = stepType == "GENERIC" && source == "MODEL"
                if isModelGeneric && pending.matchedGenerics < pending.expectedTools {
                    if let genTs = explicitTsMs {
                        let diff = genTs - turns[pending.turnIndex].timestampMs
                        if diff >= 1_000 && diff <= 600_000 {
                            let existing = turns[pending.turnIndex]
                            let dur = UInt64(diff)
                            let tps = Double(existing.outputTokens) * 1000.0 / Double(dur)
                            turns[pending.turnIndex] = TelemetryTurn(
                                id: existing.id,
                                conversationId: existing.conversationId,
                                workspaceName: existing.workspaceName,
                                stepIndex: existing.stepIndex,
                                timestampMs: existing.timestampMs,
                                hour: existing.hour,
                                timeLabel: existing.timeLabel,
                                model: existing.model,
                                inputTokens: existing.inputTokens,
                                outputTokens: existing.outputTokens,
                                cacheTokens: existing.cacheTokens,
                                thinkingTokens: existing.thinkingTokens,
                                ttftMs: existing.ttftMs,
                                durationMs: dur,
                                tps: tps,
                                contextUsedTokens: existing.contextUsedTokens,
                                contextBudgetTokens: existing.contextBudgetTokens
                            )
                        }
                    }
                    let nextMatched = pending.matchedGenerics + 1
                    pendingTurn = nextMatched < pending.expectedTools ? (pending.turnIndex, pending.expectedTools, nextMatched) : nil
                } else {
                    pendingTurn = nil
                }
            }

            let rawTools = obj["tool_calls"] as? [[String: Any]] ?? []
            if stepTsMs > 0 && !rawTools.isEmpty {
                let isErr = status == "ERROR"
                for tc in rawTools {
                    if let name = tc["name"] as? String, !name.isEmpty {
                        toolCalls.append(TelemetryToolCallEvent(timestampMs: stepTsMs, name: name, isError: isErr))
                    }
                }
            }

            let inputTokens = (obj["input_tokens"] as? NSNumber)?.uint64Value ?? 0
            let outputTokens = (obj["output_tokens"] as? NSNumber)?.uint64Value ?? 0
            let cacheTokens = (obj["cache_read_tokens"] as? NSNumber)?.uint64Value ?? 0
            let thinkingChars = (obj["thinking"] as? String)?.utf8.count ?? 0
            let thinkingTokens = UInt64(thinkingChars / 4)

            if source == "MODEL", stepTsMs > 0, (inputTokens > 0 || outputTokens > 0 || cacheTokens > 0) {
                let model = (obj["model"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? currentModel
                let date = parsedDate ?? Date(timeIntervalSince1970: TimeInterval(stepTsMs) / 1000.0)
                let hour = Calendar.current.component(.hour, from: date)
                let label = timeFmt.string(from: date)
                let durationMs = (obj["duration_ms"] as? NSNumber)?.uint64Value ?? 0
                let ttftMs = (obj["ttft_ms"] as? NSNumber)?.uint64Value ?? 0
                let tps = durationMs >= 100 ? (Double(outputTokens) * 1000.0 / Double(durationMs)) : 0

                let idx = turns.count
                turns.append(TelemetryTurn(
                    id: "\(conversationId)-\(stepIndex)-\(idx)",
                    conversationId: conversationId,
                    workspaceName: workspaceName,
                    stepIndex: stepIndex,
                    timestampMs: stepTsMs,
                    hour: min(max(hour, 0), 23),
                    timeLabel: label,
                    model: model,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    cacheTokens: cacheTokens,
                    thinkingTokens: thinkingTokens,
                    ttftMs: ttftMs,
                    durationMs: durationMs,
                    tps: tps,
                    contextUsedTokens: inputTokens + cacheTokens,
                    contextBudgetTokens: 1_000_000
                ))

                if explicitTsMs != nil && !rawTools.isEmpty && outputTokens > 0 && durationMs == 0 {
                    pendingTurn = (idx, rawTools.count, 0)
                }
            }

            if stepTsMs > 0 {
                prevTsMs = stepTsMs
            }
        }

        return (turns, toolCalls)
    }

    public static func aggregate(
        turns: [TelemetryTurn],
        toolCalls: [TelemetryToolCallEvent],
        scannedFiles: Int,
        range: TelemetryRange
    ) -> TelemetrySnapshot {
        var totalInput: UInt64 = 0
        var totalOutput: UInt64 = 0
        var totalCache: UInt64 = 0
        var totalThinking: UInt64 = 0
        var measuredOut: UInt64 = 0
        var measuredDurMs: UInt64 = 0
        var ttftSum: UInt64 = 0
        var ttftCnt: UInt64 = 0

        var hourlyTotal = Array(repeating: UInt64(0), count: 24)
        var hourlyCache = Array(repeating: UInt64(0), count: 24)
        var hourlyTurns = Array(repeating: UInt64(0), count: 24)

        struct ModelAcc {
            var turns: UInt64 = 0
            var input: UInt64 = 0
            var output: UInt64 = 0
            var cache: UInt64 = 0
            var thinking: UInt64 = 0
            var measuredOut: UInt64 = 0
            var measuredDurMs: UInt64 = 0
            var peakTps: Double = 0
            var ttftSum: UInt64 = 0
            var ttftCnt: UInt64 = 0
        }
        var modelMap: [String: ModelAcc] = [:]

        struct WsAcc {
            var convs: Set<String> = []
            var turns: UInt64 = 0
            var totalTokens: UInt64 = 0
            var cacheTokens: UInt64 = 0
            var modelTokens: [String: UInt64] = [:]
        }
        var wsMap: [String: WsAcc] = [:]

        for turn in turns {
            totalInput += turn.inputTokens
            totalOutput += turn.outputTokens
            totalCache += turn.cacheTokens
            totalThinking += turn.thinkingTokens
            if turn.durationMs >= 100 && turn.outputTokens > 0 {
                measuredOut += turn.outputTokens
                measuredDurMs += turn.durationMs
            }
            if turn.ttftMs > 0 {
                ttftSum += turn.ttftMs
                ttftCnt += 1
            }

            let h = min(max(turn.hour, 0), 23)
            hourlyTotal[h] += turn.totalTokens
            hourlyCache[h] += turn.cacheTokens
            hourlyTurns[h] += 1

            var m = modelMap[turn.model] ?? ModelAcc()
            m.turns += 1
            m.input += turn.inputTokens
            m.output += turn.outputTokens
            m.cache += turn.cacheTokens
            m.thinking += turn.thinkingTokens
            if turn.durationMs >= 100 && turn.outputTokens > 0 {
                m.measuredOut += turn.outputTokens
                m.measuredDurMs += turn.durationMs
            }
            if turn.tps > m.peakTps { m.peakTps = turn.tps }
            if turn.ttftMs > 0 {
                m.ttftSum += turn.ttftMs
                m.ttftCnt += 1
            }
            modelMap[turn.model] = m

            var w = wsMap[turn.workspaceName] ?? WsAcc()
            w.convs.insert(turn.conversationId)
            w.turns += 1
            w.totalTokens += turn.totalTokens
            w.cacheTokens += turn.cacheTokens
            w.modelTokens[turn.model, default: 0] += turn.totalTokens
            wsMap[turn.workspaceName] = w
        }

        var toolMap: [String: (calls: UInt64, errors: UInt64)] = [:]
        for tc in toolCalls {
            var entry = toolMap[tc.name] ?? (0, 0)
            entry.calls += 1
            if tc.isError { entry.errors += 1 }
            toolMap[tc.name] = entry
        }

        let avgTps = measuredDurMs > 0 ? (Double(measuredOut) * 1000.0 / Double(measuredDurMs)) : 0
        let avgTtft = ttftCnt > 0 ? (ttftSum / ttftCnt) : 0

        let hourly = (0..<24).map {
            HourlyTelemetryBucket(hour: $0, totalTokens: hourlyTotal[$0], cacheTokens: hourlyCache[$0], turns: hourlyTurns[$0])
        }

        let models = modelMap.map { name, acc in
            ModelTelemetrySummary(
                model: name,
                turns: acc.turns,
                inputTokens: acc.input,
                outputTokens: acc.output,
                cacheTokens: acc.cache,
                thinkingTokens: acc.thinking,
                avgTps: acc.measuredDurMs > 0 ? (Double(acc.measuredOut) * 1000.0 / Double(acc.measuredDurMs)) : 0,
                peakTps: acc.peakTps,
                avgTtftMs: acc.ttftCnt > 0 ? (acc.ttftSum / acc.ttftCnt) : 0
            )
        }.sorted { $0.totalTokens > $1.totalTokens }

        let workspaces = wsMap.map { name, acc in
            let topModel = acc.modelTokens.max { $0.value < $1.value }?.key ?? "-"
            return WorkspaceTelemetrySummary(
                workspace: name,
                sessions: acc.convs.count,
                turns: acc.turns,
                totalTokens: acc.totalTokens,
                cacheTokens: acc.cacheTokens,
                topModel: topModel
            )
        }.sorted { $0.totalTokens > $1.totalTokens }

        let tools = toolMap.map { ToolUsageStat(name: $0.key, calls: $0.value.calls, errors: $0.value.errors) }
            .sorted { $0.calls > $1.calls }

        let recent = Array(turns.sorted { $0.timestampMs > $1.timestampMs }.prefix(200))

        return TelemetrySnapshot(
            range: range,
            scannedFiles: scannedFiles,
            totalTurns: UInt64(turns.count),
            totalInputTokens: totalInput,
            totalOutputTokens: totalOutput,
            totalCacheTokens: totalCache,
            totalThinkingTokens: totalThinking,
            avgTps: avgTps,
            avgTtftMs: avgTtft,
            hourlyBuckets: hourly,
            models: models,
            workspaces: workspaces,
            tools: tools,
            recentTurns: recent
        )
    }

    private static func extractModelSelection(from content: String) -> String? {
        guard let marker = content.range(of: "Model Selection` from") else { return nil }
        let tail = content[marker.upperBound...]
        guard let toRange = tail.range(of: " to ") else { return nil }
        let after = tail[toRange.upperBound...]
        let firstSentence: Substring
        if let endRange = after.range(of: ". ") {
            firstSentence = after[..<endRange.lowerBound]
        } else if let newlineRange = after.rangeOfCharacter(from: .newlines) {
            firstSentence = after[..<newlineRange.lowerBound]
        } else {
            firstSentence = after
        }
        var candidate = firstSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        while candidate.hasSuffix(".") {
            candidate.removeLast()
        }
        return candidate.isEmpty ? nil : candidate
    }
}
