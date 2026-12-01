import AntigravityDomain
import AntigravityInfra
import Foundation

public struct TelemetryService: Sendable {
    public let repository: TelemetryRepository

    public init(repository: TelemetryRepository = TelemetryRepository()) {
        self.repository = repository
    }

    public func loadSnapshot(range: TelemetryRange) async -> TelemetrySnapshot {
        await repository.loadSnapshot(range: range)
    }
}
