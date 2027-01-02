import Foundation

/// Persists non-sensitive preferences in a permanent JSON config file outside the app bundle
/// (`~/Library/Application Support/RackTray/config.json`) so settings survive app updates,
/// reinstalls, and switching between `swift run` and `RackTray.app`.
/// Sensitive credentials (API token secrets & API keys) remain exclusively in macOS Keychain.
public final class SettingsStore: @unchecked Sendable {
    public let configFileURL: URL
    private let defaults: UserDefaults
    private let secretStore: SecretStoring
    private let legacyDefaultsKeys: [String]
    private let encoder: JSONEncoder
    private let decoder = JSONDecoder()

    public static var defaultConfigFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("RackTray", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public init(
        configFileURL: URL = SettingsStore.defaultConfigFileURL,
        defaults: UserDefaults = .standard,
        secretStore: SecretStoring = KeychainStore(),
        legacyDefaultsKeys: [String] = [
            "com.racktray.hud.settings.v1",
            "com.proxmon.hud.settings.v1"
        ]
    ) {
        self.configFileURL = configFileURL
        self.defaults = defaults
        self.secretStore = secretStore
        self.legacyDefaultsKeys = legacyDefaultsKeys

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = enc
    }

    public func loadSettings() -> AppSettings {
        // 1. Prefer permanent external config.json
        if FileManager.default.fileExists(atPath: configFileURL.path),
           let data = try? Data(contentsOf: configFileURL),
           let decoded = try? decoder.decode(AppSettings.self, from: data) {
            return decoded
        }

        // 2. Transparently migrate any legacy UserDefaults settings into config.json
        for key in legacyDefaultsKeys {
            if let data = defaults.data(forKey: key),
               let decoded = try? decoder.decode(AppSettings.self, from: data) {
                try? saveSettings(decoded)
                return decoded
            }
        }

        return AppSettings()
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let directory = configFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try encoder.encode(settings)
        try data.write(to: configFileURL, options: [.atomic])
    }

    public func loadProxmoxTokenSecret() throws -> String {
        try secretStore.load(for: .proxmoxTokenSecret) ?? ""
    }

    public func saveProxmoxTokenSecret(_ secret: String) throws {
        try secretStore.save(secret, for: .proxmoxTokenSecret)
    }

    public func loadRipperAPIKey() throws -> String {
        try secretStore.load(for: .ripperAPIKey) ?? ""
    }

    public func saveRipperAPIKey(_ key: String) throws {
        try secretStore.save(key, for: .ripperAPIKey)
    }

    public func loadHandBrakeAPIKey() throws -> String {
        try secretStore.load(for: .handBrakeAPIKey) ?? ""
    }

    public func saveHandBrakeAPIKey(_ key: String) throws {
        try secretStore.save(key, for: .handBrakeAPIKey)
    }

    // MARK: - Per-Instance Multi-Service Keychain Secrets (v1.7.0)

    public static func armAPIKeyAccount(for id: UUID) -> String {
        "arm.\(id.uuidString.lowercased()).apiKey"
    }

    public static func handBrakeAPIKeyAccount(for id: UUID) -> String {
        "handbrake.\(id.uuidString.lowercased()).apiKey"
    }

    public static func engramAPIKeyAccount(for id: UUID) -> String {
        "engram.\(id.uuidString.lowercased()).apiKey"
    }

    public func loadARMAPIKey(for id: UUID, fallbackToLegacy: Bool = false) throws -> String {
        if let value = try secretStore.load(forAccount: Self.armAPIKeyAccount(for: id)), !value.isEmpty {
            return value
        }
        if fallbackToLegacy {
            return try secretStore.load(for: .ripperAPIKey) ?? ""
        }
        return ""
    }

    public func saveARMAPIKey(_ key: String, for id: UUID) throws {
        try secretStore.save(key, forAccount: Self.armAPIKeyAccount(for: id))
    }

    public func deleteARMAPIKey(for id: UUID) throws {
        try secretStore.delete(forAccount: Self.armAPIKeyAccount(for: id))
    }

    public func loadHandBrakeAPIKey(for id: UUID, fallbackToLegacy: Bool = false) throws -> String {
        if let value = try secretStore.load(forAccount: Self.handBrakeAPIKeyAccount(for: id)), !value.isEmpty {
            return value
        }
        if fallbackToLegacy {
            return try secretStore.load(for: .handBrakeAPIKey) ?? ""
        }
        return ""
    }

    public func saveHandBrakeAPIKey(_ key: String, for id: UUID) throws {
        try secretStore.save(key, forAccount: Self.handBrakeAPIKeyAccount(for: id))
    }

    public func deleteHandBrakeAPIKey(for id: UUID) throws {
        try secretStore.delete(forAccount: Self.handBrakeAPIKeyAccount(for: id))
    }

    public func loadEngramAPIKey(for id: UUID) throws -> String {
        try secretStore.load(forAccount: Self.engramAPIKeyAccount(for: id)) ?? ""
    }

    public func saveEngramAPIKey(_ key: String, for id: UUID) throws {
        try secretStore.save(key, forAccount: Self.engramAPIKeyAccount(for: id))
    }

    public func deleteEngramAPIKey(for id: UUID) throws {
        try secretStore.delete(forAccount: Self.engramAPIKeyAccount(for: id))
    }

    public func clearAllSecrets() throws {
        for key in SecretKey.allCases {
            try secretStore.delete(for: key)
        }
    }
}
