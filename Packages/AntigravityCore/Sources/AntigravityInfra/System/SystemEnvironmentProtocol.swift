import AntigravityDomain
import Darwin
import Foundation

public enum UserEnvironment: Sendable {
    public static var homeDirectoryURL: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            let path = String(cString: dir)
            if !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        if let home = ProcessInfo.processInfo.environment["HOME"], !home.isEmpty {
            return URL(fileURLWithPath: home, isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }
}

public struct ProcessExecutionResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Abstracts native macOS process, Keychain, and workspace operations for testability.
public protocol SystemEnvironmentProtocol: Sendable {
    func runCommand(_ executable: String, arguments: [String], stdin: String?) async -> ProcessExecutionResult
    func findProcessPIDs(matchingPattern pattern: String) async -> [Int32]
    func terminateProcesses(pids: [Int32], force: Bool) async
    func launchApplication(named appName: String) async -> Bool
    func writeKeychainGenericPassword(service: String, accountName: String, secret: String) async -> Bool
    func openFolderInFinder(_ path: String) async
    func openURLInBrowser(_ url: URL) async
}

public struct NoOpSystemEnvironment: SystemEnvironmentProtocol {
    public init() {}

    public func runCommand(_ executable: String, arguments: [String], stdin: String?) async -> ProcessExecutionResult {
        ProcessExecutionResult(exitCode: 0, stdout: "", stderr: "")
    }

    public func findProcessPIDs(matchingPattern pattern: String) async -> [Int32] { [] }
    public func terminateProcesses(pids: [Int32], force: Bool) async {}
    public func launchApplication(named appName: String) async -> Bool { false }
    public func writeKeychainGenericPassword(service: String, accountName: String, secret: String) async -> Bool { true }
    public func openFolderInFinder(_ path: String) async {}
    public func openURLInBrowser(_ url: URL) async {}
}
