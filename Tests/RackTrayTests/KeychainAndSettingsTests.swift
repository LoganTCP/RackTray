import Foundation
import Testing
@testable import RackTrayCore

@Suite("Settings & Secret Persistence")
struct KeychainAndSettingsTests {
    @Test("Persists settings in UserDefaults and secrets in SecretStore independently")
    func roundTripsSettingsAndSecrets() throws {
        let suiteName = "com.racktray.tests.\(UUID().uuidString)"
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
        try store.saveHandBrakeAPIKey("hb-secret-key")

        let loadedSettings = store.loadSettings()
        #expect(loadedSettings == settings)
        #expect(loadedSettings.watchedContainerNames == ["Jellyfin", "Nginx", "Portainer", "AdGuard"])
        #expect(try store.loadProxmoxTokenSecret() == "super-secret-token")
        #expect(try store.loadRipperAPIKey() == "arm-secret-key")
        #expect(try store.loadHandBrakeAPIKey() == "hb-secret-key")

        // Verify raw UserDefaults JSON never contains the secret strings
        if let rawData = defaults.data(forKey: "com.racktray.hud.settings.v1"),
           let rawString = String(data: rawData, encoding: .utf8) {
            #expect(!rawString.contains("super-secret-token"))
            #expect(!rawString.contains("arm-secret-key"))
            #expect(!rawString.contains("hb-secret-key"))
        }
    }

    @Test("Migrates legacy Proxmon UserDefaults settings seamlessly")
    func migratesLegacyProxmonSettings() throws {
        let suiteName = "com.racktray.tests.legacy.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var old = AppSettings()
        old.proxmoxHostURL = "https://192.168.1.10:8006"
        old.proxmoxTokenID = "root@pam!proxmon"
        let encoded = try JSONEncoder().encode(old)
        defaults.set(encoded, forKey: "com.proxmon.hud.settings.v1")

        let store = SettingsStore(defaults: defaults, secretStore: InMemorySecretStore())
        let loaded = store.loadSettings()
        #expect(loaded.proxmoxHostURL == "https://192.168.1.10:8006")
        #expect(loaded.proxmoxTokenID == "root@pam!proxmon")
    }

    @Test("Decodes legacy v1.0.0 AppSettings JSON without handBrake field cleanly")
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
        #expect(decoded.handBrake.dockerContainerName == "handbrake")
    }
}
