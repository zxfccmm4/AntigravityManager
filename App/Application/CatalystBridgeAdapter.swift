import AntigravityCore
import Foundation
import UIKit

/// Connects AntigravityCore's SystemBridgeProtocol and ManagerCoordinator with the embedded
/// macOS AppKit MacBridge.bundle on Mac Catalyst.
final class CatalystBridgeAdapter: NSObject, SystemBridgeProtocol, MacBridgeDelegate, @unchecked Sendable {
    private var plugin: MacBridgePlugin?
    weak var coordinator: ManagerCoordinator?
    var onActivateMainWindow: (() -> Void)?

    override init() {
        super.init()
        loadPluginIfAvailable()
    }

    private func loadPluginIfAvailable() {
        #if targetEnvironment(macCatalyst)
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else { return }
        let bundleURL = plugInsURL.appendingPathComponent("MacBridge.bundle")
        guard let bundle = Bundle(url: bundleURL), bundle.load() else { return }
        if let principalClass = bundle.principalClass as? NSObject.Type,
           let instance = principalClass.init() as? MacBridgePlugin {
            self.plugin = instance
        }
        #endif
    }

    func startMenuBar(enabled: Bool) {
        plugin?.setupMenuBar(enabled: enabled, delegate: self)
    }

    func setMenuBarEnabled(_ enabled: Bool) {
        plugin?.setMenuBarEnabled(enabled)
    }

    func pushSnapshot(_ snapshot: ManagerStateSnapshot) {
        guard let plugin else { return }
        let active = snapshot.primaryActiveAccount
        let gSnap = active?.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
        let cSnap = active?.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()

        let gPct = Int((gSnap.effectivePercent ?? snapshot.avgGeminiPercentage).rounded())
        let cPct = Int((cSnap.effectivePercent ?? snapshot.avgClaudePercentage).rounded())

        let hostsPayload: [[String: Any]] = snapshot.hostStatuses.map {
            [
                "rawValue": $0.host.rawValue,
                "name": $0.host.displayName,
                "fullTitle": $0.host.fullTitle,
                "installed": $0.installed,
                "running": $0.running,
                "email": $0.activeEmail ?? ""
            ]
        }

        let healthySorted = SmartPickEngine.sort(
            snapshot.accounts.filter { !$0.isRestricted },
            by: .quotaDesc,
            preference: snapshot.config.defaultPoolPreference
        )

        let allAccountsPayload: [[String: Any]] = healthySorted.map { acc in
            let gs = acc.quota?.dualPoolSnapshot(for: .gemini) ?? DualPoolWindowSnapshot()
            let cs = acc.quota?.dualPoolSnapshot(for: .claude) ?? DualPoolWindowSnapshot()
            let g5 = gs.fiveHourPercent.map { Int($0.rounded()) } ?? -1
            let g7 = gs.weeklyPercent.map { Int($0.rounded()) } ?? -1
            let c5 = cs.fiveHourPercent.map { Int($0.rounded()) } ?? -1
            let c7 = cs.weeklyPercent.map { Int($0.rounded()) } ?? -1
            let isCurrent = acc.id == active?.id
            return [
                "id": acc.id,
                "email": acc.email,
                "tier": acc.tier.rawValue,
                "isActive": isCurrent,
                "g5h": g5,
                "g7d": g7,
                "c5h": c5,
                "c7d": c7
            ]
        }

        let maxHourTokens = max(1, snapshot.todayTelemetry.hourlyBuckets.map(\.totalTokens).max() ?? 1)
        let hourlyRatios: [Double] = snapshot.todayTelemetry.hourlyBuckets.map {
            Double($0.totalTokens) / Double(maxHourTokens)
        }
        let maxModelTokens = max(1, snapshot.todayTelemetry.models.first?.totalTokens ?? 1)
        let topModels: [[String: Any]] = snapshot.todayTelemetry.models.prefix(3).map { m in
            [
                "name": m.model,
                "tokens": AppFormatters.compactCount(m.totalTokens),
                "ratio": Double(m.totalTokens) / Double(maxModelTokens)
            ]
        }

        let payload: NSDictionary = [
            "hasAccounts": !snapshot.accounts.isEmpty,
            "isRefreshing": snapshot.isRefreshingAll,
            "healthyCount": snapshot.healthyAccountCount,
            "totalCount": snapshot.accounts.count,
            "activeEmail": active?.email ?? "尚未绑定账号",
            "activeTier": active?.tier.rawValue ?? "FREE",
            "activeGeminiPct": gPct,
            "activeClaudePct": cPct,
            "activeG5h": gSnap.fiveHourPercent.map { Int($0.rounded()) } ?? -1,
            "activeG7d": gSnap.weeklyPercent.map { Int($0.rounded()) } ?? -1,
            "activeG5hReset": AppFormatters.countdown(fromISO: gSnap.fiveHourResetTime) ?? "",
            "activeG7dReset": AppFormatters.countdown(fromISO: gSnap.weeklyResetTime) ?? "",
            "activeC5h": cSnap.fiveHourPercent.map { Int($0.rounded()) } ?? -1,
            "activeC7d": cSnap.weeklyPercent.map { Int($0.rounded()) } ?? -1,
            "activeC5hReset": AppFormatters.countdown(fromISO: cSnap.fiveHourResetTime) ?? "",
            "activeC7dReset": AppFormatters.countdown(fromISO: cSnap.weeklyResetTime) ?? "",
            "hosts": hostsPayload,
            "accounts": allAccountsPayload,
            "todayTokens": AppFormatters.compactCount(snapshot.todayTelemetry.totalTokens),
            "todayCacheRate": String(format: "%.1f%%", snapshot.todayTelemetry.cacheHitRate),
            "todayTps": String(format: "%.1f tok/s", snapshot.todayTelemetry.avgTps),
            "todayTurns": "\(snapshot.todayTelemetry.totalTurns) 轮",
            "hourlyRatios": hourlyRatios,
            "topModels": topModels
        ]
        plugin.updateMenuBarSnapshot(payload)
    }

    // MARK: - SystemBridgeProtocol

    func runCommand(_ executable: String, arguments: [String], stdin: String?) -> ProcessExecutionResult {
        guard let res = plugin?.runCommand(executable, arguments: arguments, stdin: stdin) else {
            return ProcessExecutionResult(exitCode: -1, stdout: "", stderr: "MacBridge unavailable")
        }
        return ProcessExecutionResult(
            exitCode: (res["exitCode"] as? Int32) ?? -1,
            stdout: (res["stdout"] as? String) ?? "",
            stderr: (res["stderr"] as? String) ?? ""
        )
    }

    func findProcessPIDs(matchingPattern pattern: String) -> [Int32] {
        (plugin?.findProcessPIDs(matchingPattern: pattern) ?? []).map(\.int32Value)
    }

    func terminateProcesses(pids: [Int32], force: Bool) {
        plugin?.terminateProcesses(pids.map { NSNumber(value: $0) }, force: force)
    }

    func launchApplication(named appName: String) -> Bool {
        plugin?.launchApplication(named: appName) ?? false
    }

    func openFolderInFinder(_ path: String) {
        plugin?.openFolderInFinder(path)
    }

    func openURLInBrowser(_ url: URL) {
        if let plugin {
            plugin.openURLInBrowser(url.absoluteString)
        } else {
            DispatchQueue.main.async {
                UIApplication.shared.open(url)
            }
        }
    }

    // MARK: - MacBridgeDelegate

    func macBridgeDidRequestOpenMainWindow() {
        DispatchQueue.main.async {
            if let onActivate = self.onActivateMainWindow {
                onActivate()
            } else {
                let request = UISceneSessionActivationRequest()
                UIApplication.shared.activateSceneSession(for: request) { _ in }
            }
        }
    }

    func macBridgeDidRequestRefresh() {
        Task { @MainActor [weak self] in
            await self?.coordinator?.refreshAllQuotas()
        }
    }

    func macBridgeDidRequestSmartSwitch() {
        Task { @MainActor [weak self] in
            _ = try? await self?.coordinator?.smartSwitch(target: .all)
        }
    }

    func macBridgeDidRequestSwitchAccount(_ accountId: String, targetHost: String) {
        let host = TargetHost(rawValue: targetHost) ?? .all
        Task { @MainActor [weak self] in
            if accountId == "__smart__" {
                _ = try? await self?.coordinator?.smartSwitch(target: host)
            } else {
                try? await self?.coordinator?.switchAccount(id: accountId, target: host)
            }
        }
    }

    func macBridgeDidRequestQuit() {
        Task { @MainActor [weak self] in
            self?.coordinator?.stopBackgroundServices()
        }
    }
}
