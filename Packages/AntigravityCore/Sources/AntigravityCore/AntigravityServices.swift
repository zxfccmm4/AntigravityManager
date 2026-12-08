import AntigravityDomain
import AntigravityInfra
import Foundation

/// Composition root assembling all layered domain services for the native macOS app or tests.
public struct AntigravityServices: Sendable {
    public let store: AccountStore
    public let system: SystemEnvironmentProtocol
    public let oauthClient: OAuthClient
    public let quotaClient: QuotaClient
    public let accountService: AccountService
    public let quotaService: QuotaService
    public let switchService: HostSwitchService
    public let telemetryService: TelemetryService

    public init(
        store: AccountStore,
        system: SystemEnvironmentProtocol = MacOSSystemEnvironment(),
        oauthClient: OAuthClient = OAuthClient(),
        quotaClient: QuotaClient = QuotaClient(),
        telemetryRepository: TelemetryRepository = TelemetryRepository(),
        homeDirectory: URL = UserEnvironment.homeDirectoryURL
    ) {
        self.store = store
        self.system = system
        self.oauthClient = oauthClient
        self.quotaClient = quotaClient
        self.accountService = AccountService(store: store, oauthClient: oauthClient, quotaClient: quotaClient)
        self.quotaService = QuotaService(store: store, oauthClient: oauthClient, quotaClient: quotaClient)
        self.switchService = HostSwitchService(
            store: store,
            system: system,
            oauthClient: oauthClient,
            quotaClient: quotaClient,
            homeDirectory: homeDirectory
        )
        self.telemetryService = TelemetryService(repository: telemetryRepository)
    }

    public static func makeLive() -> AntigravityServices {
        let store: AccountStore
        do {
            store = try AccountStore()
        } catch {
            let fallback = FileManager.default.temporaryDirectory
                .appendingPathComponent("antigravity_manager_swift", isDirectory: true)
            store = try! AccountStore(baseURL: fallback)
        }
        return AntigravityServices(store: store, system: MacOSSystemEnvironment())
    }
}
