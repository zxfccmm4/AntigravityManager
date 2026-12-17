import AppKit
import Darwin
import Foundation
import Synchronization

/// Native macOS system adapter replacing the former MacBridge AppKit bundle.
/// Uses non-blocking async `Process` execution and `NSWorkspace` directly in-process.
public struct MacOSSystemEnvironment: SystemEnvironmentProtocol {
    public init() {}

    public func runCommand(_ executable: String, arguments: [String], stdin: String?) async -> ProcessExecutionResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let stdinPipe: Pipe? = stdin != nil ? Pipe() : nil
                if let stdinPipe {
                    process.standardInput = stdinPipe
                }

                let group = DispatchGroup()
                group.enter()
                process.terminationHandler = { _ in
                    group.leave()
                }

                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(returning: ProcessExecutionResult(
                        exitCode: -1,
                        stdout: "",
                        stderr: error.localizedDescription
                    ))
                    return
                }

                if let stdin, let stdinPipe {
                    if let data = stdin.data(using: .utf8) {
                        try? stdinPipe.fileHandleForWriting.write(contentsOf: data)
                    }
                    try? stdinPipe.fileHandleForWriting.close()
                }

                let stdoutBox = Mutex<Data>(Data())
                let stderrBox = Mutex<Data>(Data())

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    let data = (try? stdoutPipe.fileHandleForReading.readToEnd()) ?? Data()
                    stdoutBox.withLock { $0 = data }
                    group.leave()
                }

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    let data = (try? stderrPipe.fileHandleForReading.readToEnd()) ?? Data()
                    stderrBox.withLock { $0 = data }
                    group.leave()
                }

                group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    let outStr = stdoutBox.withLock { String(data: $0, encoding: .utf8) ?? "" }
                    let errStr = stderrBox.withLock { String(data: $0, encoding: .utf8) ?? "" }
                    continuation.resume(returning: ProcessExecutionResult(
                        exitCode: process.terminationStatus,
                        stdout: outStr,
                        stderr: errStr
                    ))
                }
            }
        }
    }

    public func findProcessPIDs(matchingPattern pattern: String) async -> [Int32] {
        let res = await runCommand("/usr/bin/pgrep", arguments: ["-f", pattern], stdin: nil)
        guard res.exitCode == 0 else { return [] }
        let selfPid = ProcessInfo.processInfo.processIdentifier
        return res.stdout
            .split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
            .filter { $0 > 0 && $0 != selfPid }
    }

    public func terminateProcesses(pids: [Int32], force: Bool) async {
        let sig: Int32 = force ? SIGKILL : SIGTERM
        let selfPid = ProcessInfo.processInfo.processIdentifier
        for pid in pids where pid > 0 && pid != selfPid {
            _ = kill(pid, sig)
        }
    }

    @MainActor
    private func matchingRunningApplications(appName: String, bundleIdentifier: String?) -> [NSRunningApplication] {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        let expectedBundleName = "\(appName).app"
        return NSWorkspace.shared.runningApplications.filter { app in
            guard !app.isTerminated, app.processIdentifier != selfPid else { return false }
            if let bundleIdentifier,
               let id = app.bundleIdentifier,
               id.caseInsensitiveCompare(bundleIdentifier) == .orderedSame {
                return true
            }
            if let bundleName = app.bundleURL?.lastPathComponent,
               bundleName.caseInsensitiveCompare(expectedBundleName) == .orderedSame {
                return true
            }
            if let localizedName = app.localizedName,
               localizedName.caseInsensitiveCompare(appName) == .orderedSame {
                return true
            }
            return false
        }
    }

    public func requestGracefulQuit(appName: String, bundleIdentifier: String?) async -> Bool {
        await MainActor.run {
            let apps = matchingRunningApplications(appName: appName, bundleIdentifier: bundleIdentifier)
            for app in apps {
                _ = app.terminate()
            }
            return !apps.isEmpty
        }
    }

    public func forceTerminateApplication(appName: String, bundleIdentifier: String?) async {
        await MainActor.run {
            let apps = matchingRunningApplications(appName: appName, bundleIdentifier: bundleIdentifier)
            for app in apps {
                _ = app.forceTerminate()
            }
        }
    }

    public func isApplicationRunning(appName: String, bundleIdentifier: String?) async -> Bool {
        await MainActor.run {
            !matchingRunningApplications(appName: appName, bundleIdentifier: bundleIdentifier).isEmpty
        }
    }

    public func installedApplicationURL(named appName: String, bundleIdentifier: String?) async -> URL? {
        let fm = FileManager.default
        let candidates = [
            URL(fileURLWithPath: "/Applications/\(appName).app", isDirectory: true),
            UserEnvironment.homeDirectoryURL.appendingPathComponent("Applications/\(appName).app", isDirectory: true)
        ]
        if let found = candidates.first(where: { fm.fileExists(atPath: $0.path) }) {
            return found
        }
        if let bundleIdentifier {
            return await MainActor.run {
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
            }
        }
        return nil
    }

    public func launchApplication(named appName: String) async -> Bool {
        let knownBundleId = appName == "Antigravity" ? "com.google.antigravity" : nil
        if let appURL = await installedApplicationURL(named: appName, bundleIdentifier: knownBundleId) {
            let launchedViaWorkspace: Bool = await withCheckedContinuation { continuation in
                Task { @MainActor in
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    config.createsNewApplicationInstance = false
                    NSWorkspace.shared.openApplication(at: appURL, configuration: config) { app, error in
                        continuation.resume(returning: app != nil && error == nil)
                    }
                }
            }
            if launchedViaWorkspace {
                return true
            }
            let openPathRes = await runCommand("/usr/bin/open", arguments: [appURL.path], stdin: nil)
            if openPathRes.exitCode == 0 {
                return true
            }
        }
        let res = await runCommand("/usr/bin/open", arguments: ["-a", appName], stdin: nil)
        return res.exitCode == 0
    }

    /// Writes Keychain entry via `/usr/bin/security -i` stdin pipe matching `missuo/agyx` & `go-keyring`:
    /// no `-A` and no preemptive delete, preserving `cdat` stamps and avoiding Keychain prompts.
    public func writeKeychainGenericPassword(service: String, accountName: String, secret: String) async -> Bool {
        for s in [service, accountName, secret] where s.contains("'") || s.contains("\n") || s.contains("\r") {
            return false
        }
        let cmd = "add-generic-password -U -s '\(service)' -a '\(accountName)' -w '\(secret)'\n"
        let res = await runCommand("/usr/bin/security", arguments: ["-i"], stdin: cmd)
        return res.exitCode == 0 && res.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func readKeychainGenericPassword(service: String, accountName: String) async -> String? {
        let res = await runCommand(
            "/usr/bin/security",
            arguments: ["find-generic-password", "-s", service, "-a", accountName, "-w"],
            stdin: nil
        )
        guard res.exitCode == 0 else { return nil }
        let trimmed = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public func deleteKeychainGenericPassword(service: String, accountName: String) async -> Bool {
        let res = await runCommand(
            "/usr/bin/security",
            arguments: ["delete-generic-password", "-s", service, "-a", accountName],
            stdin: nil
        )
        return res.exitCode == 0 || res.exitCode == 44
    }

    public func readKeychainItemStamps(service: String, accountName: String) async -> KeychainStamps? {
        let res = await runCommand(
            "/usr/bin/security",
            arguments: ["find-generic-password", "-s", service, "-a", accountName],
            stdin: nil
        )
        guard res.exitCode == 0 else { return nil }
        var created: String?
        var modified: String?
        for line in res.stdout.split(separator: "\n") {
            if line.contains("\"cdat\"") { created = String(line) }
            else if line.contains("\"mdat\"") { modified = String(line) }
        }
        return KeychainStamps(created: created, modified: modified)
    }

    public func openFolderInFinder(_ path: String) async {
        await MainActor.run {
            _ = NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
        }
    }

    public func openURLInBrowser(_ url: URL) async {
        await MainActor.run {
            _ = NSWorkspace.shared.open(url)
        }
    }
}
