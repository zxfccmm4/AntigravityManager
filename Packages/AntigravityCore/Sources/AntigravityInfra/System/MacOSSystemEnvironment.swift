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

    public func launchApplication(named appName: String) async -> Bool {
        let res = await runCommand("/usr/bin/open", arguments: ["-a", appName], stdin: nil)
        return res.exitCode == 0
    }

    /// Writes Keychain entry via `/usr/bin/security -i` stdin pipe with `-A` ACL so `go-keyring` / CLI tools
    /// can read credentials seamlessly even when Antigravity Manager is Ad-hoc signed.
    public func writeKeychainGenericPassword(service: String, accountName: String, secret: String) async -> Bool {
        _ = await runCommand("/usr/bin/security", arguments: ["delete-generic-password", "-s", service, "-a", accountName], stdin: nil)
        let escaped = secret
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        let cmd = "add-generic-password -U -s \"\(service)\" -a \"\(accountName)\" -w \"\(escaped)\" -A\n"
        let res = await runCommand("/usr/bin/security", arguments: ["-i"], stdin: cmd)
        return res.exitCode == 0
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
