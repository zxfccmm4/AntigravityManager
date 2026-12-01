import Foundation
import Darwin

public enum UserEnvironment {
    /// Cross-platform (macOS + Mac Catalyst + iOS) real user home directory resolver.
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

public enum StorageError: LocalizedError {
    case invalidAccountId(String)
    case accountNotFound(String)
    case encodingFailed(String)
    case ioFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidAccountId(let id): return "非法账号 ID: \(id)"
        case .accountNotFound(let id): return "未找到账号: \(id)"
        case .encodingFailed(let msg): return "序列化失败: \(msg)"
        case .ioFailed(let msg): return "读写失败: \(msg)"
        }
    }
}

/// 独立数据目录存储引擎，默认路径 `~/.antigravity_manager_swift/`，
/// 采用 0700 目录权限与 0600 临时文件原子替换落盘，防止凭据暴露与半写入损坏。
public final class StorageManager: @unchecked Sendable {
    public static let defaultDirectoryName = ".antigravity_manager_swift"

    public let baseURL: URL
    private let lock = NSLock()
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public var accountsDirectoryURL: URL { baseURL.appendingPathComponent("accounts", isDirectory: true) }
    public var indexFileURL: URL { baseURL.appendingPathComponent("accounts.json", isDirectory: false) }
    public var configFileURL: URL { baseURL.appendingPathComponent("config.json", isDirectory: false) }
    public var deviceHistoryDirectoryURL: URL { baseURL.appendingPathComponent("device_history", isDirectory: true) }
    public var originalDeviceFileURL: URL { baseURL.appendingPathComponent("device_original.json", isDirectory: false) }

    public init(baseURL: URL? = nil) throws {
        if let baseURL {
            self.baseURL = baseURL
        } else {
            let home = UserEnvironment.homeDirectoryURL
            self.baseURL = home.appendingPathComponent(Self.defaultDirectoryName, isDirectory: true)
        }

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = enc
        self.decoder = JSONDecoder()

        try ensurePrivateDirectory(self.baseURL)
        try ensurePrivateDirectory(self.accountsDirectoryURL)
        try ensurePrivateDirectory(self.deviceHistoryDirectoryURL)
    }

    // MARK: - Validation & Atomic Secure IO

    public static func isSafeAccountId(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 128, id != ".", id != ".." else { return false }
        if id.contains("..") || id.contains("/") || id.contains("\\") { return false }
        return !id.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }

    private func ensurePrivateDirectory(_ url: URL) throws {
        if !fileManager.fileExists(atPath: url.path) {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } else {
            try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
    }

    public func atomicWriteSecure(_ data: Data, to destination: URL) throws {
        let parent = destination.deletingLastPathComponent()
        try ensurePrivateDirectory(parent)
        let tmpName = ".\(destination.lastPathComponent).\(UUID().uuidString).tmp"
        let tmpURL = parent.appendingPathComponent(tmpName, isDirectory: false)

        // Create file directly with 0600 permissions to avoid TOCTOU permission window
        let fd = open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw StorageError.ioFailed("无法创建临时文件 \(tmpURL.lastPathComponent) (errno=\(errno))")
        }

        var writeError: Error?
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var totalWritten = 0
            while totalWritten < rawBuffer.count {
                let written = write(fd, base.advanced(by: totalWritten), rawBuffer.count - totalWritten)
                if written < 0 {
                    writeError = StorageError.ioFailed("写入失败 (errno=\(errno))")
                    break
                }
                totalWritten += written
            }
        }
        _ = fsync(fd)
        close(fd)

        if let writeError {
            try? fileManager.removeItem(at: tmpURL)
            throw writeError
        }

        if rename(tmpURL.path, destination.path) != 0 {
            let err = errno
            try? fileManager.removeItem(at: tmpURL)
            throw StorageError.ioFailed("原子替换失败 (errno=\(err))")
        }
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }

    private func accountFileURL(for id: String) throws -> URL {
        guard Self.isSafeAccountId(id) else {
            throw StorageError.invalidAccountId(id)
        }
        return accountsDirectoryURL.appendingPathComponent("\(id).json", isDirectory: false)
    }

    // MARK: - Config

    public func loadConfig() -> AppConfig {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: configFileURL),
              let config = try? decoder.decode(AppConfig.self, from: data) else {
            return AppConfig()
        }
        return config
    }

    public func saveConfig(_ config: AppConfig) throws {
        lock.lock()
        defer { lock.unlock() }
        let data = try encoder.encode(config)
        try atomicWriteSecure(data, to: configFileURL)
    }

    // MARK: - Account Index & CRUD

    public func loadIndex() -> AccountIndexFile {
        lock.lock()
        defer { lock.unlock() }
        return loadIndexUnlocked()
    }

    private func loadIndexUnlocked() -> AccountIndexFile {
        guard let data = try? Data(contentsOf: indexFileURL),
              let idx = try? decoder.decode(AccountIndexFile.self, from: data) else {
            return AccountIndexFile()
        }
        return idx
    }

    private func saveIndexUnlocked(_ index: AccountIndexFile) throws {
        let data = try encoder.encode(index)
        try atomicWriteSecure(data, to: indexFileURL)
    }

    public func listAccounts() -> [Account] {
        lock.lock()
        defer { lock.unlock() }

        let index = loadIndexUnlocked()
        var ordered: [Account] = []
        var seen = Set<String>()

        for summary in index.accounts {
            if let url = try? accountFileURL(for: summary.id),
               let data = try? Data(contentsOf: url),
               let acc = try? decoder.decode(Account.self, from: data) {
                ordered.append(acc)
                seen.insert(acc.id)
            }
        }

        // Pick up any account JSON files not yet in index
        if let files = try? fileManager.contentsOfDirectory(at: accountsDirectoryURL, includingPropertiesForKeys: nil) {
            for url in files where url.pathExtension == "json" {
                if let data = try? Data(contentsOf: url),
                   let acc = try? decoder.decode(Account.self, from: data),
                   !seen.contains(acc.id) {
                    ordered.append(acc)
                    seen.insert(acc.id)
                }
            }
        }

        return ordered
    }

    public func loadAccount(id: String) throws -> Account {
        lock.lock()
        defer { lock.unlock() }
        let url = try accountFileURL(for: id)
        guard let data = try? Data(contentsOf: url) else {
            throw StorageError.accountNotFound(id)
        }
        return try decoder.decode(Account.self, from: data)
    }

    public func saveAccount(_ account: Account) throws {
        lock.lock()
        defer { lock.unlock() }

        let url = try accountFileURL(for: account.id)
        let data = try encoder.encode(account)
        try atomicWriteSecure(data, to: url)

        var index = loadIndexUnlocked()
        let summary = AccountSummary(from: account)
        if let existingIdx = index.accounts.firstIndex(where: { $0.id == account.id }) {
            index.accounts[existingIdx] = summary
        } else {
            index.accounts.append(summary)
        }
        try saveIndexUnlocked(index)
    }

    public func upsertAccountByEmail(_ account: Account) throws -> Account {
        lock.lock()
        defer { lock.unlock() }

        var index = loadIndexUnlocked()
        let normalizedEmail = account.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        var target = account
        if let existing = index.accounts.first(where: { $0.email.lowercased() == normalizedEmail }) {
            target.id = existing.id
            if let oldUrl = try? accountFileURL(for: existing.id),
               let oldData = try? Data(contentsOf: oldUrl),
               let oldAccount = try? decoder.decode(Account.self, from: oldData) {
                if target.deviceProfile == nil {
                    target.deviceProfile = oldAccount.deviceProfile
                }
                if target.tags.isEmpty {
                    target.tags = oldAccount.tags
                }
                target.createdAt = oldAccount.createdAt
            }
        }

        let url = try accountFileURL(for: target.id)
        let data = try encoder.encode(target)
        try atomicWriteSecure(data, to: url)

        let summary = AccountSummary(from: target)
        if let idx = index.accounts.firstIndex(where: { $0.id == target.id }) {
            index.accounts[idx] = summary
        } else {
            index.accounts.append(summary)
        }
        try saveIndexUnlocked(index)
        return target
    }

    public func deleteAccounts(ids: [String]) throws {
        lock.lock()
        defer { lock.unlock() }

        let idSet = Set(ids)
        for id in idSet {
            if let url = try? accountFileURL(for: id), fileManager.fileExists(atPath: url.path) {
                try? fileManager.removeItem(at: url)
            }
            let histURL = deviceHistoryDirectoryURL.appendingPathComponent("\(id).json")
            if fileManager.fileExists(atPath: histURL.path) {
                try? fileManager.removeItem(at: histURL)
            }
        }

        var index = loadIndexUnlocked()
        index.accounts.removeAll { idSet.contains($0.id) }
        if let cur = index.currentAccountId, idSet.contains(cur) { index.currentAccountId = nil }
        if let cur = index.currentClassicAccountId, idSet.contains(cur) { index.currentClassicAccountId = nil }
        if let cur = index.currentIdeAccountId, idSet.contains(cur) { index.currentIdeAccountId = nil }
        if let cur = index.currentAgyAccountId, idSet.contains(cur) { index.currentAgyAccountId = nil }
        if let cur = index.currentAcpAccountId, idSet.contains(cur) { index.currentAcpAccountId = nil }
        try saveIndexUnlocked(index)
    }

    public func reorderAccounts(orderedIds: [String]) throws {
        lock.lock()
        defer { lock.unlock() }

        var index = loadIndexUnlocked()
        let map = Dictionary(uniqueKeysWithValues: index.accounts.map { ($0.id, $0) })
        var newList: [AccountSummary] = []
        var used = Set<String>()
        for id in orderedIds {
            if let item = map[id], !used.contains(id) {
                newList.append(item)
                used.insert(id)
            }
        }
        for item in index.accounts where !used.contains(item.id) {
            newList.append(item)
        }
        index.accounts = newList
        try saveIndexUnlocked(index)
    }

    public func recordActiveAccount(id: String, for host: TargetHost) throws {
        lock.lock()
        defer { lock.unlock() }

        var index = loadIndexUnlocked()
        index.currentAccountId = id
        switch host {
        case .app:
            index.currentClassicAccountId = id
        case .ide:
            index.currentIdeAccountId = id
        case .plugin:
            index.currentAcpAccountId = id
        case .agy:
            index.currentAgyAccountId = id
        case .all:
            index.currentClassicAccountId = id
            index.currentIdeAccountId = id
            index.currentAcpAccountId = id
            index.currentAgyAccountId = id
        }
        try saveIndexUnlocked(index)
    }

    // MARK: - Device Fingerprint Snapshots & Original Backup

    public func loadDeviceHistory(accountId: String) -> [DeviceProfileSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        guard Self.isSafeAccountId(accountId) else { return [] }
        let url = deviceHistoryDirectoryURL.appendingPathComponent("\(accountId).json")
        guard let data = try? Data(contentsOf: url),
              let list = try? decoder.decode([DeviceProfileSnapshot].self, from: data) else {
            return []
        }
        return list
    }

    public func saveDeviceHistory(_ history: [DeviceProfileSnapshot], accountId: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard Self.isSafeAccountId(accountId) else {
            throw StorageError.invalidAccountId(accountId)
        }
        let url = deviceHistoryDirectoryURL.appendingPathComponent("\(accountId).json")
        let data = try encoder.encode(history)
        try atomicWriteSecure(data, to: url)
    }

    public func loadOriginalDeviceProfile() -> DeviceProfile? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: originalDeviceFileURL) else { return nil }
        return try? decoder.decode(DeviceProfile.self, from: data)
    }

    public func saveOriginalDeviceProfileIfNeeded(_ profile: DeviceProfile) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !fileManager.fileExists(atPath: originalDeviceFileURL.path) else { return }
        let data = try encoder.encode(profile)
        try atomicWriteSecure(data, to: originalDeviceFileURL)
    }

    // MARK: - Portable JSON Backup Export / Import (Compatible with original Antigravity-Manager exports)

    public func exportBackupData() throws -> Data {
        let accounts = listAccounts()
        let bundle = AccountBackupBundle(accounts: accounts)
        return try encoder.encode(bundle)
    }

    public func importBackupData(_ data: Data, overwriteExisting: Bool = true) throws -> Int {
        // Support 3 backup schemas:
        // 1. AccountBackupBundle { accounts: [Account] }
        // 2. Direct [Account] array
        // 3. Minimal [{ email, refresh_token, name?, tags? }] array
        var importedAccounts: [Account] = []

        if let bundle = try? decoder.decode(AccountBackupBundle.self, from: data) {
            importedAccounts = bundle.accounts
        } else if let directArray = try? decoder.decode([Account].self, from: data) {
            importedAccounts = directArray
        } else if let raw = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for item in raw {
                if let email = item["email"] as? String,
                   let rt = (item["refresh_token"] as? String) ?? ((item["token"] as? [String: Any])?["refresh_token"] as? String),
                   !email.isEmpty, !rt.isEmpty {
                    let accessToken = (item["access_token"] as? String) ?? ((item["token"] as? [String: Any])?["access_token"] as? String) ?? ""
                    let name = item["name"] as? String
                    let tags = item["tags"] as? [String] ?? []
                    let token = TokenInfo(accessToken: accessToken, refreshToken: rt)
                    importedAccounts.append(Account(email: email, name: name, token: token, tags: tags))
                }
            }
        } else {
            throw StorageError.encodingFailed("无法识别的备份 JSON 格式")
        }

        let existingEmails = Set(listAccounts().map { $0.email.lowercased() })
        var count = 0
        for acc in importedAccounts {
            if !overwriteExisting && existingEmails.contains(acc.email.lowercased()) {
                continue
            }
            _ = try upsertAccountByEmail(acc)
            count += 1
        }
        return count
    }

    public func storageFootprintBytes() -> UInt64 {
        guard let enumerator = fileManager.enumerator(at: baseURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: UInt64 = 0
        for case let url as URL in enumerator {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += UInt64(size)
            }
        }
        return total
    }
}
