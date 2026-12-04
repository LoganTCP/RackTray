import Foundation

public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let secretStore: SecretStoring
    private let settingsKey: String
    private let legacySettingsKey: String?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(
        defaults: UserDefaults = .standard,
        secretStore: SecretStoring = KeychainStore(),
        settingsKey: String = "com.racktray.hud.settings.v1",
        legacySettingsKey: String? = "com.proxmon.hud.settings.v1"
    ) {
        self.defaults = defaults
        self.secretStore = secretStore
        self.settingsKey = settingsKey
        self.legacySettingsKey = legacySettingsKey
    }

    public func loadSettings() -> AppSettings {
        let data = defaults.data(forKey: settingsKey)
            ?? legacySettingsKey.flatMap { defaults.data(forKey: $0) }
        guard let data else {
            return AppSettings()
        }
        do {
            return try decoder.decode(AppSettings.self, from: data)
        } catch {
            return AppSettings()
        }
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let data = try encoder.encode(settings)
        defaults.set(data, forKey: settingsKey)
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

    public func clearAllSecrets() throws {
        for key in SecretKey.allCases {
            try secretStore.delete(for: key)
        }
    }
}
