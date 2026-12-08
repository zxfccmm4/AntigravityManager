import AntigravityDomain
import Foundation

/// 零代理只读本地遥测仓库（actor 隔离），解析 `~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl`，
/// 按 `(mtime, size)` 做文件级内存缓存，未改动文件零重复解析。
public actor TelemetryRepository {
    private struct CachedFileResult: Sendable {
        let mtimeMs: Int64
        let size: UInt64
        let workspaceName: String
        let turns: [TelemetryTurn]
        let toolCalls: [TelemetryToolCallEvent]
    }

    private let baseGeminiDir: URL
    private var fileCache: [String: CachedFileResult] = [:]

    public init(baseGeminiDir: URL = UserEnvironment.homeDirectoryURL.appendingPathComponent(".gemini/antigravity", isDirectory: true)) {
        self.baseGeminiDir = baseGeminiDir
    }

    public func loadSnapshot(range: TelemetryRange) -> TelemetrySnapshot {
        let fm = FileManager.default
        let brainDir = baseGeminiDir.appendingPathComponent("brain", isDirectory: true)
        let cutoff = range.cutoffTimestampMs

        var allTurns: [TelemetryTurn] = []
        var allToolCalls: [TelemetryToolCallEvent] = []
        var scannedCount = 0

        if let convDirs = try? fm.contentsOfDirectory(
            at: brainDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for dir in convDirs {
                let transcriptURL = dir.appendingPathComponent(".system_generated/logs/transcript.jsonl")
                guard fm.fileExists(atPath: transcriptURL.path) else { continue }
                scannedCount += 1
                let convId = dir.lastPathComponent
                if let parsed = loadOrParseTranscript(url: transcriptURL, conversationId: convId, cutoffMs: cutoff) {
                    if let cutoff {
                        allTurns.append(contentsOf: parsed.turns.filter { $0.timestampMs >= cutoff })
                        allToolCalls.append(contentsOf: parsed.toolCalls.filter { $0.timestampMs >= cutoff })
                    } else {
                        allTurns.append(contentsOf: parsed.turns)
                        allToolCalls.append(contentsOf: parsed.toolCalls)
                    }
                }
            }
        }

        return TelemetryParser.aggregate(
            turns: allTurns,
            toolCalls: allToolCalls,
            scannedFiles: scannedCount,
            range: range
        )
    }

    private func loadOrParseTranscript(url: URL, conversationId: String, cutoffMs: Int64?) -> CachedFileResult? {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              let modDate = attrs[.modificationDate] as? Date,
              let fileSize = (attrs[.size] as? NSNumber)?.uint64Value else {
            return nil
        }
        let mtimeMs = Int64(modDate.timeIntervalSince1970 * 1000)

        // Skip historical transcripts whose file modification time predates the requested window.
        if let cutoffMs, mtimeMs < cutoffMs - 60_000 {
            return nil
        }

        if let cached = fileCache[url.path], cached.mtimeMs == mtimeMs && cached.size == fileSize {
            return cached
        }

        // Guard against excessively huge transcript files in memory (>64MB)
        guard fileSize <= 64 * 1024 * 1024,
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }

        let workspace = String(conversationId.prefix(8))
        let parsed = TelemetryParser.parseTranscriptJSONL(content, conversationId: conversationId, workspaceName: workspace)
        let result = CachedFileResult(
            mtimeMs: mtimeMs,
            size: fileSize,
            workspaceName: workspace,
            turns: parsed.turns,
            toolCalls: parsed.toolCalls
        )
        fileCache[url.path] = result
        return result
    }
}
