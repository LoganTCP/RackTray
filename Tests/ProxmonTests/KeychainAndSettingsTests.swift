import Foundation
import Testing
@testable import ProxmonCore

@Suite("Settings & Secret Persistence")
struct KeychainAndSettingsTests {
    @Test("Persists settings in UserDefaults and secrets in SecretStore independently")
    func roundTripsSettingsAndSecrets() throws {
        let suiteName = "com.proxmon.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let memorySecrets = InMemorySecretStore()
        let store = SettingsStore(defaults: defaults, secretStore: memorySecrets)

        var settings = AppSettings()
        settings.proxmoxHostURL = "https://10.0.0.5:8006"
        settings.proxmoxTokenID = "monitor@pve!hud"
        settings.watchedContainersCSV = "Jellyfin, Nginx, Portainer, AdGuard"
        settings.allowSelfSignedCerts = true
        settings.offload.sourcePath = "/Users/logan/Music"
        settings.offload.destinationTarget = "logan@nas:/tank/music/"
        settings.offload.targetType = .ssh

        try store.saveSettings(settings)
        try store.saveProxmoxTokenSecret("super-secret-token")
        try store.saveRipperAPIKey("arm-secret-key")

        let loadedSettings = store.loadSettings()
        #expect(loadedSettings == settings)
        #expect(loadedSettings.watchedContainerNames == ["Jellyfin", "Nginx", "Portainer", "AdGuard"])
        #expect(try store.loadProxmoxTokenSecret() == "super-secret-token")
        #expect(try store.loadRipperAPIKey() == "arm-secret-key")

        // Verify raw UserDefaults JSON never contains the secret strings
        if let rawData = defaults.data(forKey: "com.proxmon.hud.settings.v1"),
           let rawString = String(data: rawData, encoding: .utf8) {
            #expect(!rawString.contains("super-secret-token"))
            #expect(!rawString.contains("arm-secret-key"))
        }
    }
}
