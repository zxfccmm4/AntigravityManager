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
    private(set) var activeLowQuotaAlert: LowQuotaAlertPayload?
    private(set) var lowQuotaCountdownRemaining: Int?
    private(set) var lowQuotaPanelPopTrigger: Int = 0
    private(set) var notchFeedbackMessage: ToastMessage?
    private var activeHostsCache: [String: [TargetHost]] = [:]

    // MARK: - Private Tasks

    @ObservationIgnored private var hasBootstrapped = false
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var activeMonitorTask: Task<Void, Never>?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var notchFeedbackDismissTask: Task<Void, Never>?
    @ObservationIgnored private var lowQuotaCountdownTask: Task<Void, Never>?
    @ObservationIgnored private var dismissedLowQuotaFingerprints: Set<String> = []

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
        } else {
            evaluateLowQuotaAlert(popMenuBar: true)
        }
    }

    func stopBackgroundServices() {
        pollingTask?.cancel()
        pollingTask = nil
        activeMonitorTask?.cancel()
        activeMonitorTask = nil
        lowQuotaCountdownTask?.cancel()
        lowQuotaCountdownTask = nil
        notchFeedbackDismissTask?.cancel()
        notchFeedbackDismissTask = nil
    }

    private func restartPollingLoop() {
        pollingTask?.cancel()
        pollingTask = nil
        activeMonitorTask?.cancel()
        activeMonitorTask = nil

        if config.quotaPollingEnabled {
            let minutes = max(1, config.quotaPollingIntervalMinutes)
            pollingTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(minutes * 60))
                    guard !Task.isCancelled, let self else { break }
                    if !self.accounts.isEmpty {
                        await self.refreshAllQuotas(silent: true)
                    }
                    await self.refreshTodayTelemetry()
                }
            }
        }

        // Fast adaptive monitor for currently bound active account(s) so quota drops
        // (and 5h low-quota threshold crossings) are detected within seconds rather than waiting
        // for the full-fleet polling interval.
        if config.quotaPollingEnabled || config.lowQuotaAlertEnabled {
            activeMonitorTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { break }
                    let interval = self.computeActiveMonitorIntervalSeconds()
                    try? await Task.sleep(for: .seconds(interval))
                    guard !Task.isCancelled else { break }
                    await self.refreshActiveAccountsSilently()
                }
            }
        }
    }

    private func computeActiveMonitorIntervalSeconds() -> Int {
        guard !accounts.isEmpty else { return 60 }
        let isAnyHostRunning = runningHostsCount > 0
        if !isAnyHostRunning {
            return 120
        }
        let threshold = Double(config.autoSwitchThresholdPercent)
        let activeIds = Set(distinctBoundAccountIds)
        let minFiveHour: Double? = accounts
            .filter { activeIds.contains($0.id) }
            .flatMap { acc -> [Double] in
                guard let q = acc.quota else { return [] }
                return [
                    q.dualPoolSnapshot(for: .gemini).fiveHourPercent,
                    q.dualPoolSnapshot(for: .claude).fiveHourPercent
                ].compactMap { $0 }
            }
            .min()

        if let minFiveHour, minFiveHour <= max(threshold + 10.0, 15.0) {
            return 20
        }
        return 45
    }

    private func refreshActiveAccountsSilently() async {
        guard !accounts.isEmpty, !isRefreshingAll, switchingHost == nil else { return }

        // First re-detect local hosts in case the user switched accounts externally.
        let latestHosts = await services.switchService.detectActiveHosts(accounts: accounts, config: config)
        hostStatuses = latestHosts
        rebuildActiveHostsCache()

        var targetIds: [String] = distinctBoundAccountIds
        if targetIds.isEmpty, let primary = primaryActiveAccount {
            targetIds = [primary.id]
        }

        // Also include up to 2 accounts whose 5h/weekly reset window just elapsed.
        let now = Date()
        let expiredIds = accounts
            .filter { !targetIds.contains($0.id) && !$0.isRestricted && ($0.quota?.hasExpiredResetWindow(now: now) == true) }
            .prefix(2)
            .map(\.id)
        targetIds.append(contentsOf: expiredIds)

        guard !targetIds.isEmpty else { return }

        var anyRefreshed = false
        for id in targetIds {
            guard !Task.isCancelled, !refreshingAccountIds.contains(id) else { continue }
            if (try? await services.quotaService.refreshQuota(accountId: id)) != nil {
                anyRefreshed = true
            }
        }

        if anyRefreshed {
            lastRefreshDate = Date()
            await reloadLocalState()
            evaluateLowQuotaAlert(popMenuBar: true)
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
        let previous = config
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

        if !next.lowQuotaAlertEnabled {
            if activeLowQuotaAlert?.isPreview == false {
                clearLowQuotaAlertState()
            }
        } else if previous.lowQuotaAlertEnabled != next.lowQuotaAlertEnabled
            || previous.autoSwitchThresholdPercent != next.autoSwitchThresholdPercent {
            evaluateLowQuotaAlert(popMenuBar: true)
        }
    }

    // MARK: - 5h Low-Quota Alert & Auto-Switch Guard

    func evaluateLowQuotaAlert(popMenuBar: Bool = true) {
        let threshold = config.autoSwitchThresholdPercent
        let recoveredIds = LowQuotaMonitor.recoveredAccountIds(accounts: accounts, thresholdPercent: threshold)
        if !recoveredIds.isEmpty {
            dismissedLowQuotaFingerprints = dismissedLowQuotaFingerprints.filter { fp in
                guard let accountId = fp.split(separator: "|", maxSplits: 1).first.map(String.init) else {
                    return true
                }
                return !recoveredIds.contains(accountId)
            }
        }

        guard config.lowQuotaAlertEnabled else {
            if activeLowQuotaAlert?.isPreview == false {
                clearLowQuotaAlertState()
            }
            return
        }

        guard switchingHost == nil else { return }

        let nextAlert = LowQuotaMonitor.evaluate(
            accounts: accounts,
            hostStatuses: hostStatuses,
            config: config,
            dismissedFingerprints: dismissedLowQuotaFingerprints
        )

        guard let nextAlert else {
            if activeLowQuotaAlert?.isPreview == false {
                clearLowQuotaAlertState()
            }
            return
        }

        // Already displaying this exact breach window; avoid resetting countdown or re-popping.
        if let existing = activeLowQuotaAlert, !existing.isPreview, existing.fingerprint == nextAlert.fingerprint {
            return
        }

        presentLowQuotaAlert(nextAlert, popMenuBar: popMenuBar)
    }

    func showNotchFeedback(_ message: String, symbol: String = "checkmark.circle.fill", tone: ToastMessage.Tone = .success) {
        notchFeedbackDismissTask?.cancel()
        withAnimation(.spring(duration: 0.34, bounce: 0.2)) {
            notchFeedbackMessage = ToastMessage(message: message, symbol: symbol, tone: tone)
        }
        notchFeedbackDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(duration: 0.30, bounce: 0)) {
                self.notchFeedbackMessage = nil
            }
        }
    }

    func confirmLowQuotaSwitch(isAutoTriggered: Bool = false) async {
        guard let alert = activeLowQuotaAlert else { return }
        clearLowQuotaAlertState()

        if alert.isPreview {
            if let candidate = alert.recommendedCandidate {
                let targetEmail = displayEmail(candidate.account.email)
                let msg = isAutoTriggered
                    ? "预览：倒计时结束，将自动热切至 \(targetEmail)"
                    : "预览：已确认热切至 \(targetEmail)（未改动宿主）"
                showToast(msg, symbol: "bolt.circle.fill", tone: .info)
                if config.notchAlertEnabled {
                    showNotchFeedback(msg, symbol: "checkmark.circle.fill", tone: .success)
                }
            } else {
                showToast("模拟演示：弹窗流程正常（当前无备用健康账号）", symbol: "checkmark.circle.fill", tone: .info)
            }
            return
        }

        guard let candidate = alert.recommendedCandidate else {
            showToast(SwitchError.noHealthyAccountAvailable.localizedDescription, symbol: "exclamationmark.triangle.fill", tone: .warning)
            return
        }

        if alert.switchTarget == .all || alert.affectedHosts.count <= 1 {
            await switchAccount(id: candidate.account.id, target: alert.switchTarget)
        } else {
            for host in alert.affectedHosts {
                await switchAccount(id: candidate.account.id, target: host)
            }
        }

        let targetEmail = displayEmail(candidate.account.email)
        if config.notchAlertEnabled {
            showNotchFeedback("已热切至 \(targetEmail)", symbol: "bolt.circle.fill", tone: .success)
        }
        if isAutoTriggered {
            showToast(
                "5h 额度达到 \(alert.thresholdPercent)% 界限，已自动热切至 \(targetEmail)",
                symbol: "bolt.fill",
                tone: .success
            )
        }
    }

    func dismissLowQuotaAlert(userCancelled: Bool = true) {
        guard let alert = activeLowQuotaAlert else { return }
        clearLowQuotaAlertState()

        if !alert.isPreview {
            dismissedLowQuotaFingerprints.insert(alert.fingerprint)
        }

        if userCancelled && alert.autoSwitchEnabled && alert.recommendedCandidate != nil {
            showToast("已取消本次自动切号，当前 5h 重置窗口内不再重复提醒", symbol: "bell.slash.fill", tone: .info)
            if config.notchAlertEnabled {
                showNotchFeedback("已取消本次自动切号", symbol: "bell.slash.fill", tone: .info)
            }
        }
    }

    func triggerLowQuotaPreviewAlert() {
        let threshold = max(1, min(config.autoSwitchThresholdPercent, 50))
        let simulatedPct = Double(max(0, threshold - 1))

        let previewAccount = primaryActiveAccount ?? Account(
            id: "preview-active",
            email: "demo.primary@gmail.com",
            name: "Demo Primary",
            token: TokenInfo(accessToken: "", refreshToken: "")
        )

        let candidate: SmartPickRecommendation? = {
            if let real = LowQuotaMonitor.pickReplacementCandidate(
                from: accounts,
                excludingAccountId: previewAccount.id,
                breaches: [LowQuotaBreach(pool: .claude5h, currentPercent: simulatedPct, resetTimeISO: nil)],
                thresholdPercent: threshold,
                config: config
            ) {
                return real
            }
            let standby = Account(
                id: "preview-standby",
                email: "demo.standby@gmail.com",
                name: "Standby Pro",
                token: TokenInfo(accessToken: "", refreshToken: "")
            )
            return SmartPickRecommendation(account: standby, effectiveScore: 96, reason: "剩余配额最高（96%）")
        }()

        let previewAlert = LowQuotaAlertPayload(
            fingerprint: "preview-\(UUID().uuidString)",
            account: previewAccount,
            affectedHosts: TargetHost.individualHosts,
            switchTarget: .all,
            breaches: [
                LowQuotaBreach(
                    pool: .claude5h,
                    currentPercent: simulatedPct,
                    resetTimeISO: ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600 * 3))
                )
            ],
            thresholdPercent: threshold,
            recommendedCandidate: candidate,
            autoSwitchEnabled: config.autoSwitchOnDepleted,
            autoSwitchDelaySeconds: config.lowQuotaAutoSwitchDelaySeconds,
            isPreview: true
        )

        presentLowQuotaAlert(previewAlert, popMenuBar: true)
    }

    private func presentLowQuotaAlert(_ alert: LowQuotaAlertPayload, popMenuBar: Bool) {
        lowQuotaCountdownTask?.cancel()
        lowQuotaCountdownTask = nil

        withAnimation(.spring(duration: 0.28, bounce: 0.14)) {
            activeLowQuotaAlert = alert
            lowQuotaCountdownRemaining = (alert.autoSwitchEnabled && alert.recommendedCandidate != nil)
                ? alert.autoSwitchDelaySeconds
                : nil
        }

        if popMenuBar {
            lowQuotaPanelPopTrigger += 1
        }

        if alert.autoSwitchEnabled, alert.recommendedCandidate != nil {
            let alertId = alert.id
            let totalSeconds = max(3, alert.autoSwitchDelaySeconds)
            lowQuotaCountdownTask = Task { [weak self] in
                var remaining = totalSeconds
                while remaining > 0 {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self, self.activeLowQuotaAlert?.id == alertId else {
                        return
                    }
                    remaining -= 1
                    withAnimation(.linear(duration: 0.2)) {
                        self.lowQuotaCountdownRemaining = remaining
                    }
                }
                guard !Task.isCancelled, let self, self.activeLowQuotaAlert?.id == alertId else {
                    return
                }
                await self.confirmLowQuotaSwitch(isAutoTriggered: true)
            }
        }
    }

    private func clearLowQuotaAlertState() {
        lowQuotaCountdownTask?.cancel()
        lowQuotaCountdownTask = nil
        withAnimation(.easeOut(duration: 0.18)) {
            activeLowQuotaAlert = nil
            lowQuotaCountdownRemaining = nil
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
            evaluateLowQuotaAlert(popMenuBar: true)
        } catch {
            showToast("刷新失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle.fill", tone: .error)
        }
    }

    func refreshAllQuotas(silent: Bool = false) async {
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
        if !silent {
            showToast("配额刷新完成（\(summary.succeeded)/\(summary.total)）")
        }
        evaluateLowQuotaAlert(popMenuBar: true)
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
            if activeLowQuotaAlert?.isPreview == false {
                evaluateLowQuotaAlert(popMenuBar: false)
            }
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
