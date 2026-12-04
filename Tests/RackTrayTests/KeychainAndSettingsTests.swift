import Foundation
import Testing
@testable import RackTrayCore

@Suite("Settings & Secret Persistence")
struct KeychainAndSettingsTests {
    @Test("Persists settings in permanent config.json and secrets in SecretStore independently")
    func roundTripsSettingsAndSecrets() throws {
        let suiteName = "com.racktray.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("racktray-config-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let configURL = tempDir.appendingPathComponent("config.json")

        let memorySecrets = InMemorySecretStore()
        let store = SettingsStore(configFileURL: configURL, defaults: defaults, secretStore: memorySecrets)

        var settings = AppSettings()
        settings.showProxmoxModule = true
        settings.showRipperModule = false
        settings.showBackupModule = true
        settings.popoverWidth = 460
        settings.popoverHeight = 720
        settings.proxmoxHostURL = "https://10.0.0.5:8006"
        settings.proxmoxTokenID = "monitor@pve!hud"
        settings.watchedContainersCSV = "Jellyfin, Nginx, Portainer, AdGuard"
        settings.allowSelfSignedCerts = true
        settings.offload.sourcePath = "/Users/logan/Documents/Projects"
        settings.offload.destinationTarget = "logan@nas:/tank/backups/"
        settings.offload.targetType = .ssh

        try store.saveSettings(settings)
        try store.saveProxmoxTokenSecret("super-secret-token")
        try store.saveRipperAPIKey("arm-secret-key")
        try store.saveHandBrakeAPIKey("hb-secret-key")

        #expect(FileManager.default.fileExists(atPath: configURL.path))

        let loadedSettings = store.loadSettings()
        #expect(loadedSettings == settings)
        #expect(loadedSettings.showRipperModule == false)
        #expect(loadedSettings.popoverWidth == 460)
        #expect(loadedSettings.popoverHeight == 720)
        #expect(loadedSettings.watchedContainerNames == ["Jellyfin", "Nginx", "Portainer", "AdGuard"])
        #expect(try store.loadProxmoxTokenSecret() == "super-secret-token")
        #expect(try store.loadRipperAPIKey() == "arm-secret-key")
        #expect(try store.loadHandBrakeAPIKey() == "hb-secret-key")

        // Verify permanent config.json NEVER contains secret strings
        let rawString = try String(contentsOf: configURL, encoding: .utf8)
        #expect(!rawString.contains("super-secret-token"))
        #expect(!rawString.contains("arm-secret-key"))
        #expect(!rawString.contains("hb-secret-key"))
    }

    @Test("Migrates legacy Proxmon UserDefaults settings automatically into permanent config.json")
    func migratesLegacyProxmonSettingsToConfigFile() throws {
        let suiteName = "com.racktray.tests.legacy.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("racktray-migrate-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let configURL = tempDir.appendingPathComponent("config.json")

        var old = AppSettings()
        old.proxmoxHostURL = "https://192.168.1.10:8006"
        old.proxmoxTokenID = "root@pam!proxmon"
        let encoded = try JSONEncoder().encode(old)
        defaults.set(encoded, forKey: "com.proxmon.hud.settings.v1")

        let store = SettingsStore(configFileURL: configURL, defaults: defaults, secretStore: InMemorySecretStore())
        let loaded = store.loadSettings()
        #expect(loaded.proxmoxHostURL == "https://192.168.1.10:8006")
        #expect(loaded.proxmoxTokenID == "root@pam!proxmon")
        // Confirm migration persisted permanent config.json
        #expect(FileManager.default.fileExists(atPath: configURL.path))
    }

    @Test("Decodes legacy v1.0.0 AppSettings JSON without new v1.1/v1.2 fields cleanly")
    func decodesLegacySettingsWithoutHandBrake() throws {
        let legacyJSON = """
        {
          "proxmoxHostURL": "https://192.168.1.10:8006",
          "proxmoxNodeName": "pve",
          "proxmoxTokenID": "root@pam!proxmon",
          "allowSelfSignedCerts": true,
          "watchedContainersCSV": "Jellyfin, Nginx, Portainer",
          "ripperMode": "http",
          "ripperEndpointURL": "http://192.168.1.25:8080/json?mode=joblist",
          "ripperLogPath": "",
          "ripperAllowSelfSignedCerts": false,
          "notifyOnRipCompletion": true,
          "offload": {
            "sourcePath": "",
            "targetType": "ssh",
            "destinationTarget": "",
            "sshPort": 22,
            "sshIdentityFile": "",
            "rsyncBinaryPath": "/usr/bin/rsync",
            "preserveTrailingSlash": true
          },
          "notifyOnOffloadCompletion": true,
          "pollIntervalSeconds": 10,
          "demoModeEnabled": false
        }
        """

        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.proxmoxHostURL == "https://192.168.1.10:8006")
        #expect(decoded.handBrake.enabled == false)
        #expect(decoded.showProxmoxModule == true)
        #expect(decoded.showRipperModule == true)
        #expect(decoded.showBackupModule == true)
        #expect(decoded.popoverHeight == 0.0)
    }
}
