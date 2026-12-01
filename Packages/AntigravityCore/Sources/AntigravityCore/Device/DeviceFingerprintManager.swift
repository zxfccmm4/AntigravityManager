import Foundation

public enum DeviceFingerprintManager {
    private static let auth0Charset = Array("abcdefghijklmnopqrstuvwxyz0123456789")

    /// Generate a hardware fingerprint compliant with Antigravity / VS Code telemetry conventions.
    public static func generateProfile() -> DeviceProfile {
        var rng = SystemRandomNumberGenerator()
        let suffix = String((0..<32).map { _ in auth0Charset.randomElement(using: &rng)! })
        let machineId = "auth0|user_\(suffix)"
        let macMachineId = UUID().uuidString.lowercased()
        let devDeviceId = UUID().uuidString.lowercased()
        let sqmId = "{\(UUID().uuidString.uppercased())}"
        return DeviceProfile(
            machineId: machineId,
            macMachineId: macMachineId,
            devDeviceId: devDeviceId,
            sqmId: sqmId
        )
    }

    public static func readProfile(fromStorageJSON url: URL) -> DeviceProfile? {
        guard let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let machineId = dict["telemetry.machineId"] as? String
        let macMachineId = dict["telemetry.macMachineId"] as? String
        let devDeviceId = dict["telemetry.devDeviceId"] as? String
        let sqmId = dict["telemetry.sqmId"] as? String
        guard let machineId, let devDeviceId else { return nil }
        return DeviceProfile(
            machineId: machineId,
            macMachineId: macMachineId ?? UUID().uuidString.lowercased(),
            devDeviceId: devDeviceId,
            sqmId: sqmId ?? "{\(UUID().uuidString.uppercased())}"
        )
    }

    public static func writeProfile(_ profile: DeviceProfile, toStorageJSON url: URL, storage: StorageManager) throws {
        var dict: [String: Any] = [:]
        if let existing = try? Data(contentsOf: url),
           let parsed = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            dict = parsed
        }
        dict["telemetry.machineId"] = profile.machineId
        dict["telemetry.macMachineId"] = profile.macMachineId
        dict["telemetry.devDeviceId"] = profile.devDeviceId
        dict["telemetry.sqmId"] = profile.sqmId

        let data = try JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])
        try storage.atomicWriteSecure(data, to: url)
    }

    public static func bindProfile(
        _ profile: DeviceProfile,
        label: String,
        to account: inout Account,
        storage: StorageManager
    ) throws -> [DeviceProfileSnapshot] {
        var history = storage.loadDeviceHistory(accountId: account.id)
        if let previous = account.deviceProfile, previous != profile {
            history.insert(DeviceProfileSnapshot(label: "Previous", profile: previous), at: 0)
        }
        history.insert(DeviceProfileSnapshot(label: label, profile: profile), at: 0)
        if history.count > 20 {
            history = Array(history.prefix(20))
        }
        account.deviceProfile = profile
        try storage.saveAccount(account)
        try storage.saveDeviceHistory(history, accountId: account.id)
        return history
    }
}
