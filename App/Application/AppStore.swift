import AntigravityCore
import Foundation
import Observation
import SwiftUI

/// 统一响应式状态容器（`@MainActor @Observable`），由主窗口与菜单栏浮窗直接共享。
@MainActor
@Observable
final class AppStore {
    let services: AntigravityServices

    // MARK: - Domain State

    private(set) var accounts: [Account] = []
    private(set) var hostStatuses: [HostActiveStatus] = []
    private(set) var config: AppConfig = AppConfig()
    private(set) var todayTelemetry: TelemetrySnapshot = .empty(range: .today)
    private(set) var isRefreshingAll: Bool = false
    private(set) var refreshingAccountIds: Set<String> = []
    private(set) var switchingHost: TargetHost?
    private(set) var lastRefreshDate: Date?
    private(set) var storageFootprintBytes: UInt64 = 0
    private(set) var diagnostics: [DiagnosticCheckItem] = []
    private(set) var isRunningDiagnostics: Bool = false

    // MARK: - Shell & Navigation State

    var selectedSection: NavigationSection = .dashboard
    var selectedSettingsTab: SettingsTab = .general
    var selectedAccountDetailId: String?
    var isAddAccountSheetPresented: Bool = false
    private(set) var currentToast: ToastMessage?
    private var activeHostsCache: [String: [TargetHost]] = [:]

    // MARK: - Private Tasks

    @ObservationIgnored private var hasBootstrapped = false
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?

    init(services: AntigravityServices) {
        self.services = services
    }

    static func makeLive() -> AppStore {
        AppStore(services: .makeLive())
    }

    // MARK: - Computed Metrics

    var healthyAccountCount: Int {
        accounts.filter { !$0.isRestricted }.count
    }

    var avgGeminiPercentage: Double {
        let vals = accounts.compactMap { $0.isRestricted ? nil : $0.quota?.effectiveGeminiPercentage }
        guard !vals.isEmpty else { return 0 }
        return vals.reduce(0, +) / Double(vals.count)
    }

    var avgClaudePercentage: Double {
        let vals = accounts.compactMap { $0.isRestricted ? nil : $0.quota?.effectiveClaudePercentage }
        guard !vals.isEmpty else { return 0 }
        return vals.reduce(0, +) / Double(vals.count)
    }

    var primaryActiveAccount: Account? {
        for host in TargetHost.individualHosts {
            if let acc = account(forHost: host) {
                return acc
            }
        }
        return accounts.first
    }

    var runningHostsCount: Int {
        hostStatuses.filter(\.running).count
    }

    var installedHostsCount: Int {
        hostStatuses.filter(\.installed).count
    }

    var distinctBoundAccountIds: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for status in hostStatuses {
            if let acc = account(forHost: status.host), seen.insert(acc.id).inserted {
                result.append(acc.id)
            }
        }
        return result
    }

    var isSplitHostBound: Bool {
        distinctBoundAccountIds.count > 1
    }

    func hostStatus(for host: TargetHost) -> HostActiveStatus? {
        hostStatuses.first(where: { $0.host == host })
    }

    func account(forHost host: TargetHost) -> Account? {
        guard let status = hostStatus(for: host) else { return nil }
        if let id = status.matchedAccountId, let acc = accounts.first(where: { $0.id == id }) {
            return acc
        }
        if let email = status.activeEmail?.lowercased(),
           let acc = accounts.first(where: { $0.email.lowercased() == email }) {
            return acc
        }
        return nil
    }

    var recommendation: SmartPickRecommendation? {
        let activeIds = Set(hostStatuses.compactMap(\.matchedAccountId))
        return SmartPickEngine.pickBest(
            from: accounts,
            filter: AccountSelectionFilter(
                strategy: config.defaultStrategy,
                preferPool: config.defaultPoolPreference,
                healthyOnly: true,
                excludeAccountIds: accounts.count > 1 ? activeIds : []
            )
        ) ?? SmartPickEngine.pickBest(
            from: accounts,
            filter: AccountSelectionFilter(
                strategy: config.defaultStrategy,
                preferPool: config.defaultPoolPreference,
                healthyOnly: true
            )
        )
    }

    var healthyAccountsSorted: [Account] {
        SmartPickEngine.sort(
            accounts.filter { !$0.isRestricted },
            by: .quotaDesc,
            preference: config.defaultPoolPreference
        )
    }

    var preferredColorScheme: ColorScheme? {
        switch config.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    // MARK: - Account Privacy Masking

    var isAccountMasked: Bool {
        config.maskAccountInfo
    }

    func toggleAccountMasking(showToast feedback: Bool = true) {
        let nextValue = !config.maskAccountInfo
        updateConfig { $0.maskAccountInfo = nextValue }
        if feedback {
            showToast(
                nextValue ? "已开启账号隐私打码" : "已关闭账号隐私打码",
                symbol: nextValue ? "eye.slash.fill" : "eye.fill",
                tone: .info
            )
        }
    }

    func displayEmail(_ email: String) -> String {
        AccountPrivacyMask.maskEmail(email, masked: config.maskAccountInfo)
    }

    func displayEmail(_ email: String?) -> String? {
        email.map { AccountPrivacyMask.maskEmail($0, masked: config.maskAccountInfo) }
    }

    func displayTitle(for account: Account) -> String {
        AccountPrivacyMask.maskDisplayTitle(for: account, masked: config.maskAccountInfo)
    }

    func displayIdentifier(_ identifier: String) -> String {
        AccountPrivacyMask.maskIdentifier(identifier, masked: config.maskAccountInfo)
    }

    func activeHosts(for account: Account) -> [TargetHost] {
        activeHostsCache[account.id] ?? []
    }

    private func rebuildActiveHostsCache() {
        var map: [String: [TargetHost]] = [:]
        let emailToId = Dictionary(accounts.map { ($0.email.lowercased(), $0.id) }, uniquingKeysWith: { first, _ in first })
        for status in hostStatuses {
            let matchedId = status.matchedAccountId ?? status.activeEmail.flatMap { emailToId[$0.lowercased()] }
            if let matchedId {
                map[matchedId, default: []].append(status.host)
            }
        }
        activeHostsCache = map
    }

    func account(by id: String) -> Account? {
        accounts.first(where: { $0.id == id })
    }

    // MARK: - Lifecycle

    func bootstrapIfNeeded() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true

        config = await services.accountService.loadConfig()
        if !config.maskAccountInfo && UserDefaults.standard.bool(forKey: "menubar.hideAccountEmail") {
            UserDefaults.standard.removeObject(forKey: "menubar.hideAccountEmail")
            updateConfig { $0.maskAccountInfo = true }
        }
        await reloadLocalState()
        await refreshTodayTelemetry()
        restartPollingLoop()

        if config.startupRefresh && !accounts.isEmpty {
            Task { await refreshAllQuotas() }
        }
    }

    func stopBackgroundServices() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    private func restartPollingLoop() {
        pollingTask?.cancel()
        guard config.quotaPollingEnabled else { return }
        let minutes = max(1, config.quotaPollingIntervalMinutes)
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(minutes * 60))
                guard !Task.isCancelled, let self else { break }
                if !self.accounts.isEmpty {
                    await self.refreshAllQuotas()
                }
                await self.refreshTodayTelemetry()
            }
        }
    }

    func reloadLocalState() async {
        let loadedAccounts = await services.accountService.listAccounts()
        let detectedHosts = await services.switchService.detectActiveHosts(accounts: loadedAccounts, config: config)
        let footprint = await services.accountService.storageFootprintBytes()
        accounts = loadedAccounts
        hostStatuses = detectedHosts
        storageFootprintBytes = footprint
        rebuildActiveHostsCache()
    }

    // MARK: - Toast Feedback

    func showToast(_ message: String, symbol: String = "checkmark.circle.fill", tone: ToastMessage.Tone = .success) {
        toastDismissTask?.cancel()
        withAnimation(.spring(duration: 0.36, bounce: 0.22)) {
            currentToast = ToastMessage(message: message, symbol: symbol, tone: tone)
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(duration: 0.28, bounce: 0)) {
                self.currentToast = nil
            }
        }
    }

    // MARK: - Config

    func updateConfig(_ mutate: (inout AppConfig) -> Void) {
        var next = config
        mutate(&next)
        config = next
        restartPollingLoop()
        Task {
            do {
                try await services.accountService.saveConfig(next)
            } catch {
                showToast("保存配置失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
            }
        }
    }

    // MARK: - Account Management

    func addAccountWithRefreshToken(
        refreshToken: String,
        profile: OAuthClientProfile = .standard,
        tags: [String] = []
    ) async throws -> Account {
        let saved = try await services.accountService.addAccountWithRefreshToken(
            refreshToken: refreshToken,
            profile: profile,
            tags: tags
        )
        await reloadLocalState()
        showToast("已添加账号 \(displayEmail(saved.email))")
        return saved
    }

    func completeOAuthCode(
        rawCodeOrURL: String,
        redirectURI: String,
        profile: OAuthClientProfile = .standard,
        tags: [String] = []
    ) async throws -> Account {
        let saved = try await services.accountService.completeOAuthCode(
            rawCodeOrURL: rawCodeOrURL,
            redirectURI: redirectURI,
            profile: profile,
            tags: tags
        )
        await reloadLocalState()
        showToast("已添加账号 \(displayEmail(saved.email))")
        return saved
    }

    func updateAccount(_ account: Account, silent: Bool = false) async {
        do {
            try await services.accountService.updateAccount(account)
            await reloadLocalState()
            if !silent {
                showToast("已保存账号更改")
            }
        } catch {
            showToast("保存失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    func deleteAccounts(ids: [String]) async {
        do {
            try await services.accountService.deleteAccounts(ids: ids)
            if let currentId = selectedAccountDetailId, ids.contains(currentId) {
                selectedAccountDetailId = nil
            }
            await reloadLocalState()
            showToast("已删除 \(ids.count) 个账号", symbol: "trash.fill", tone: .info)
        } catch {
            showToast("删除失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    func unblockAccount(id: String) async {
        do {
            let acc = try await services.accountService.unblockAccount(id: id)
            await reloadLocalState()
            showToast("已解除 \(displayEmail(acc.email)) 的锁定状态", symbol: "lock.open.fill", tone: .success)
        } catch {
            showToast("解除锁定失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    func setAccountDisabled(id: String, disabled: Bool, reason: String? = nil) async {
        do {
            let acc = try await services.accountService.setAccountDisabled(id: id, disabled: disabled, reason: reason)
            await reloadLocalState()
            showToast(disabled ? "已禁用 \(displayEmail(acc.email))" : "已启用 \(displayEmail(acc.email))", symbol: disabled ? "pause.circle.fill" : "checkmark.circle.fill", tone: .info)
        } catch {
            showToast("操作失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    // MARK: - Quota & Ban Probe

    func refreshQuota(accountId: String) async {
        guard !refreshingAccountIds.contains(accountId) else { return }
        refreshingAccountIds.insert(accountId)
        defer { refreshingAccountIds.remove(accountId) }

        do {
            let outcome = try await services.quotaService.refreshQuota(accountId: accountId)
            lastRefreshDate = Date()
            await reloadLocalState()
            if let warning = outcome.transientWarning {
                showToast(warning, symbol: "exclamationmark.triangle.fill", tone: .warning)
            } else {
                showToast("已刷新 \(displayEmail(outcome.account.email)) 配额")
            }
        } catch {
            showToast("刷新失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    func refreshAllQuotas() async {
        guard !isRefreshingAll else { return }
        isRefreshingAll = true
        defer { isRefreshingAll = false }

        let targetIds = accounts.map(\.id)
        let summary = await services.quotaService.refreshAllQuotas(
            accountIds: targetIds,
            maxConcurrency: config.refreshConcurrency
        )
        lastRefreshDate = Date()
        await reloadLocalState()
        await refreshTodayTelemetry()
        showToast("配额刷新完成（\(summary.succeeded)/\(summary.total)）")
    }

    func probeBan(accountId: String) async {
        do {
            let (acc, outcome) = try await services.quotaService.probeBan(accountId: accountId)
            await reloadLocalState()
            switch outcome {
            case .banned(let info):
                showToast("\(displayEmail(acc.email)) 检测到上游封禁（\(info.code)）", symbol: "exclamationmark.shield.fill", tone: .error)
            case .notBanned:
                showToast("\(displayEmail(acc.email)) 数据面探针正常，未被封禁", symbol: "checkmark.shield.fill", tone: .success)
            case .unknown:
                showToast("\(displayEmail(acc.email)) 探针返回不确定状态，保持原状", symbol: "questionmark.circle.fill", tone: .warning)
            }
        } catch {
            showToast("探针失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    // MARK: - Host Switching & Fingerprints

    func switchAccount(id: String, target: TargetHost, forceRestart: Bool? = nil) async {
        switchingHost = target
        defer { switchingHost = nil }

        do {
            let acc = try await services.switchService.switchAccount(id: id, target: target, forceRestart: forceRestart)
            await reloadLocalState()
            showToast("已将 \(target.fullTitle) 切换至 \(displayEmail(acc.email))", symbol: "bolt.fill", tone: .success)
        } catch {
            showToast("切号失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    func smartSwitch(target: TargetHost = .all) async {
        guard let rec = recommendation else {
            showToast(SwitchError.noHealthyAccountAvailable.localizedDescription, symbol: "exclamationmark.triangle.fill", tone: .warning)
            return
        }
        await switchAccount(id: rec.account.id, target: target)
    }

    func loadDeviceHistory(accountId: String) async -> [DeviceProfileSnapshot] {
        await services.accountService.loadDeviceHistory(accountId: accountId)
    }

    func bindNewDeviceProfile(accountId: String, profile: DeviceProfile, label: String = "Generated") async -> [DeviceProfileSnapshot] {
        do {
            let history = try await services.accountService.bindNewDeviceProfile(accountId: accountId, profile: profile, label: label)
            await reloadLocalState()
            showToast("已绑定独立设备指纹（\(label)）", symbol: "cpu.fill", tone: .success)
            return history
        } catch {
            showToast("绑定指纹失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
            return []
        }
    }

    func restoreOriginalHostDevice(for host: TargetHost) async {
        do {
            try await services.switchService.restoreOriginalHostDevice(for: host)
            showToast("已为 \(host.fullTitle) 恢复原始主机指纹", symbol: "arrow.uturn.backward.circle.fill", tone: .success)
        } catch {
            showToast("恢复指纹失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    // MARK: - Telemetry & Diagnostics

    func fetchTelemetry(range: TelemetryRange) async -> TelemetrySnapshot {
        let snapshot = await services.telemetryService.loadSnapshot(range: range)
        if range == .today {
            todayTelemetry = snapshot
        }
        return snapshot
    }

    func refreshTodayTelemetry() async {
        todayTelemetry = await services.telemetryService.loadSnapshot(range: .today)
    }

    func runDiagnostics() async {
        isRunningDiagnostics = true
        defer { isRunningDiagnostics = false }
        diagnostics = await services.switchService.runDiagnostics(
            config: config,
            fingerprint: services.quotaClient.fingerprint
        )
    }

    // MARK: - Backup & System Workspace

    func exportBackupData() async throws -> Data {
        try await services.accountService.exportBackup()
    }

    func importBackupData(_ data: Data, overwriteExisting: Bool = true) async {
        do {
            let count = try await services.accountService.importBackup(data: data, overwriteExisting: overwriteExisting)
            await reloadLocalState()
            showToast("已导入 \(count) 个账号", symbol: "square.and.arrow.down.fill", tone: .success)
        } catch {
            showToast("导入失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    func revealDataDirectoryInFinder() {
        let path = services.store.baseURL.path
        Task {
            await services.system.openFolderInFinder(path)
        }
    }

    func openURLInBrowser(_ url: URL) {
        Task {
            await services.system.openURLInBrowser(url)
        }
    }

    func navigateToAccountDetail(_ accountId: String) {
        selectedSection = .accounts
        selectedAccountDetailId = accountId
    }
}
