import Foundation

// MARK: - Host Status & Diagnostics

public struct HostActiveStatus: Equatable, Sendable {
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

public enum DiagnosticSeverity: String, Sendable {
    case ok
    case warning
    case error
}

public struct DiagnosticCheckItem: Identifiable, Equatable, Sendable {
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

public enum TelemetryRange: String, CaseIterable, Sendable {
    case today
    case sevenDays
    case thirtyDays
    case all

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

public struct TelemetryTurn: Identifiable, Equatable, Sendable {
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

    public var totalTokens: UInt64 {
        inputTokens + outputTokens + cacheTokens
    }

    public var cacheHitRate: Double {
        let denom = inputTokens + cacheTokens
        guard denom > 0 else { return 0 }
        return Double(cacheTokens) / Double(denom) * 100.0
    }
}

public struct ModelTelemetrySummary: Identifiable, Equatable, Sendable {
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

    public var totalTokens: UInt64 {
        inputTokens + outputTokens + cacheTokens
    }

    public var cacheHitRate: Double {
        let denom = inputTokens + cacheTokens
        guard denom > 0 else { return 0 }
        return Double(cacheTokens) / Double(denom) * 100.0
    }
}

public struct WorkspaceTelemetrySummary: Identifiable, Equatable, Sendable {
    public var id: String { workspace }
    public let workspace: String
    public let sessions: Int
    public let turns: UInt64
    public let totalTokens: UInt64
    public let cacheTokens: UInt64
    public let topModel: String
}

public struct ToolUsageStat: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let calls: UInt64
    public let errors: UInt64
}

public struct HourlyTelemetryBucket: Equatable, Sendable {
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

public struct TelemetrySnapshot: Equatable, Sendable {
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
            hourlyBuckets: (0..<24).map { HourlyTelemetryBucket(hour: $0, totalTokens: 0, cacheTokens: 0, turns: 0) },
            models: [],
            workspaces: [],
            tools: [],
            recentTurns: []
        )
    }
}
