import Foundation

// MARK: - Host Status & Diagnostics

public struct HostActiveStatus: Equatable, Hashable, Identifiable, Sendable {
    public var id: String { host.rawValue }
    public let host: TargetHost
    public let installed: Bool
    public let running: Bool
    public let activeEmail: String?
    public let matchedAccountId: String?
    public let storagePath: String?

    public init(
        host: TargetHost,
        installed: Bool,
        running: Bool,
        activeEmail: String?,
        matchedAccountId: String?,
        storagePath: String?
    ) {
        self.host = host
        self.installed = installed
        self.running = running
        self.activeEmail = activeEmail
        self.matchedAccountId = matchedAccountId
        self.storagePath = storagePath
    }
}

public enum DiagnosticSeverity: String, Hashable, Sendable {
    case ok
    case warning
    case error
}

public struct DiagnosticCheckItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let severity: DiagnosticSeverity

    public init(id: String = UUID().uuidString, title: String, detail: String, severity: DiagnosticSeverity) {
        self.id = id
        self.title = title
        self.detail = detail
        self.severity = severity
    }
}

// MARK: - Telemetry Models

public enum TelemetryRange: String, CaseIterable, Identifiable, Hashable, Sendable {
    case today
    case sevenDays
    case thirtyDays
    case all

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .today: return "今日"
        case .sevenDays: return "7 天"
        case .thirtyDays: return "30 天"
        case .all: return "全部"
        }
    }

    public var cutoffTimestampMs: Int64? {
        let calendar = Calendar.current
        let now = Date()
        switch self {
        case .today:
            let start = calendar.startOfDay(for: now)
            return Int64(start.timeIntervalSince1970 * 1000)
        case .sevenDays:
            return Int64(now.addingTimeInterval(-7 * 86400).timeIntervalSince1970 * 1000)
        case .thirtyDays:
            return Int64(now.addingTimeInterval(-30 * 86400).timeIntervalSince1970 * 1000)
        case .all:
            return nil
        }
    }
}

public struct TelemetryToolCallEvent: Equatable, Hashable, Sendable {
    public let timestampMs: Int64
    public let name: String
    public let isError: Bool

    public init(timestampMs: Int64, name: String, isError: Bool) {
        self.timestampMs = timestampMs
        self.name = name
        self.isError = isError
    }
}

public struct TelemetryTurn: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let conversationId: String
    public let workspaceName: String
    public let stepIndex: UInt64
    public let timestampMs: Int64
    public let hour: Int
    public let timeLabel: String
    public let model: String
    public let inputTokens: UInt64
    public let outputTokens: UInt64
    public let cacheTokens: UInt64
    public let thinkingTokens: UInt64
    public let ttftMs: UInt64
    public let durationMs: UInt64
    public let tps: Double
    public let contextUsedTokens: UInt64
    public let contextBudgetTokens: UInt64

    public init(
        id: String,
        conversationId: String,
        workspaceName: String,
        stepIndex: UInt64,
        timestampMs: Int64,
        hour: Int,
        timeLabel: String,
        model: String,
        inputTokens: UInt64,
        outputTokens: UInt64,
        cacheTokens: UInt64,
        thinkingTokens: UInt64,
        ttftMs: UInt64,
        durationMs: UInt64,
        tps: Double,
        contextUsedTokens: UInt64,
        contextBudgetTokens: UInt64
    ) {
        self.id = id
        self.conversationId = conversationId
        self.workspaceName = workspaceName
        self.stepIndex = stepIndex
        self.timestampMs = timestampMs
        self.hour = hour
        self.timeLabel = timeLabel
        self.model = model
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheTokens = cacheTokens
        self.thinkingTokens = thinkingTokens
        self.ttftMs = ttftMs
        self.durationMs = durationMs
        self.tps = tps
        self.contextUsedTokens = contextUsedTokens
        self.contextBudgetTokens = contextBudgetTokens
    }

    public var totalTokens: UInt64 {
        inputTokens + outputTokens + cacheTokens
    }

    public var cacheHitRate: Double {
        let denom = inputTokens + cacheTokens
        guard denom > 0 else { return 0 }
        return Double(cacheTokens) / Double(denom) * 100.0
    }
}

public struct ModelTelemetrySummary: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { model }
    public let model: String
    public let turns: UInt64
    public let inputTokens: UInt64
    public let outputTokens: UInt64
    public let cacheTokens: UInt64
    public let thinkingTokens: UInt64
    public let avgTps: Double
    public let peakTps: Double
    public let avgTtftMs: UInt64

    public init(
        model: String,
        turns: UInt64,
        inputTokens: UInt64,
        outputTokens: UInt64,
        cacheTokens: UInt64,
        thinkingTokens: UInt64,
        avgTps: Double,
        peakTps: Double,
        avgTtftMs: UInt64
    ) {
        self.model = model
        self.turns = turns
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheTokens = cacheTokens
        self.thinkingTokens = thinkingTokens
        self.avgTps = avgTps
        self.peakTps = peakTps
        self.avgTtftMs = avgTtftMs
    }

    public var totalTokens: UInt64 {
        inputTokens + outputTokens + cacheTokens
    }

    public var cacheHitRate: Double {
        let denom = inputTokens + cacheTokens
        guard denom > 0 else { return 0 }
        return Double(cacheTokens) / Double(denom) * 100.0
    }
}

public struct WorkspaceTelemetrySummary: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { workspace }
    public let workspace: String
    public let sessions: Int
    public let turns: UInt64
    public let totalTokens: UInt64
    public let cacheTokens: UInt64
    public let topModel: String

    public init(
        workspace: String,
        sessions: Int,
        turns: UInt64,
        totalTokens: UInt64,
        cacheTokens: UInt64,
        topModel: String
    ) {
        self.workspace = workspace
        self.sessions = sessions
        self.turns = turns
        self.totalTokens = totalTokens
        self.cacheTokens = cacheTokens
        self.topModel = topModel
    }
}

public struct ToolUsageStat: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let calls: UInt64
    public let errors: UInt64

    public init(name: String, calls: UInt64, errors: UInt64) {
        self.name = name
        self.calls = calls
        self.errors = errors
    }
}

public struct HourlyTelemetryBucket: Identifiable, Equatable, Hashable, Sendable {
    public var id: Int { hour }
    public let hour: Int
    public let totalTokens: UInt64
    public let cacheTokens: UInt64
    public let turns: UInt64

    public init(hour: Int, totalTokens: UInt64 = 0, cacheTokens: UInt64 = 0, turns: UInt64 = 0) {
        self.hour = hour
        self.totalTokens = totalTokens
        self.cacheTokens = cacheTokens
        self.turns = turns
    }
}

public struct TelemetrySnapshot: Equatable, Hashable, Sendable {
    public let range: TelemetryRange
    public let scannedFiles: Int
    public let totalTurns: UInt64
    public let totalInputTokens: UInt64
    public let totalOutputTokens: UInt64
    public let totalCacheTokens: UInt64
    public let totalThinkingTokens: UInt64
    public let avgTps: Double
    public let avgTtftMs: UInt64
    public let hourlyBuckets: [HourlyTelemetryBucket]
    public let models: [ModelTelemetrySummary]
    public let workspaces: [WorkspaceTelemetrySummary]
    public let tools: [ToolUsageStat]
    public let recentTurns: [TelemetryTurn]

    public init(
        range: TelemetryRange,
        scannedFiles: Int,
        totalTurns: UInt64,
        totalInputTokens: UInt64,
        totalOutputTokens: UInt64,
        totalCacheTokens: UInt64,
        totalThinkingTokens: UInt64,
        avgTps: Double,
        avgTtftMs: UInt64,
        hourlyBuckets: [HourlyTelemetryBucket],
        models: [ModelTelemetrySummary],
        workspaces: [WorkspaceTelemetrySummary],
        tools: [ToolUsageStat],
        recentTurns: [TelemetryTurn]
    ) {
        self.range = range
        self.scannedFiles = scannedFiles
        self.totalTurns = totalTurns
        self.totalInputTokens = totalInputTokens
        self.totalOutputTokens = totalOutputTokens
        self.totalCacheTokens = totalCacheTokens
        self.totalThinkingTokens = totalThinkingTokens
        self.avgTps = avgTps
        self.avgTtftMs = avgTtftMs
        self.hourlyBuckets = hourlyBuckets
        self.models = models
        self.workspaces = workspaces
        self.tools = tools
        self.recentTurns = recentTurns
    }

    public var totalTokens: UInt64 {
        totalInputTokens + totalOutputTokens + totalCacheTokens
    }

    public var cacheHitRate: Double {
        let denom = totalInputTokens + totalCacheTokens
        guard denom > 0 else { return 0 }
        return Double(totalCacheTokens) / Double(denom) * 100.0
    }

    public static func empty(range: TelemetryRange = .today) -> TelemetrySnapshot {
        TelemetrySnapshot(
            range: range,
            scannedFiles: 0,
            totalTurns: 0,
            totalInputTokens: 0,
            totalOutputTokens: 0,
            totalCacheTokens: 0,
            totalThinkingTokens: 0,
            avgTps: 0,
            avgTtftMs: 0,
            hourlyBuckets: (0..<24).map { HourlyTelemetryBucket(hour: $0) },
            models: [],
            workspaces: [],
            tools: [],
            recentTurns: []
        )
    }
}
