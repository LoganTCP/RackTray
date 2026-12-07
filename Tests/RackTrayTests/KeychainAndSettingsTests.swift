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
        // Existing configured users skip first-time onboarding automatically
        #expect(decoded.hasCompletedOnboarding == true)
        #expect(decoded.themePreset == .tahoeSunset)
        #expect(decoded.menuBarIcon == .serverRack)
        #expect(decoded.notifyOnMissedBackupCatchUp == true)
        #expect(decoded.checkForUpdatesOnStart == true)
        #expect(decoded.automaticallyInstallUpdates == false)
        #expect(decoded.offload.schedule.runMissedOnWakeOrLaunch == false)
    }

    @Test("Parses and formats CustomThemeConfig hex colors cleanly")
    func parsesAndFormatsCustomThemeHex() {
        let parsed = CustomThemeConfig.parseHex("#FA7A24")
        #expect(parsed != nil)
        #expect(abs((parsed?.r ?? 0) - (250.0 / 255.0)) < 0.005)
        #expect(abs((parsed?.g ?? 0) - (122.0 / 255.0)) < 0.005)
        #expect(abs((parsed?.b ?? 0) - (36.0 / 255.0)) < 0.005)

        let formatted = CustomThemeConfig.formatHex(r: 250.0 / 255.0, g: 122.0 / 255.0, b: 36.0 / 255.0)
        #expect(formatted == "#FA7A24")
        #expect(CustomThemeConfig.parseHex("invalid") == nil)
    }

    @Test("Survives hand-edited invalid themePreset in config.json without wiping server settings")
    func survivesInvalidThemePresetInConfig() throws {
        let handEditedJSON = """
        {
          "proxmoxHostURL": "https://192.168.1.10:8006",
          "proxmoxTokenID": "root@pam!racktray",
          "themePreset": "default",
          "appearanceMode": "invalid_mode",
          "hasCompletedOnboarding": true
        }
        """

        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(handEditedJSON.utf8))
        #expect(decoded.proxmoxHostURL == "https://192.168.1.10:8006")
        #expect(decoded.proxmoxTokenID == "root@pam!racktray")
        #expect(decoded.themePreset == .tahoeSunset)
        #expect(decoded.appearanceMode == .system)
        #expect(decoded.hasCompletedOnboarding == true)
    }

    @Test("Splits and composes EndpointURLParts with plain-text defaults and IPv6 bracketing")
    func splitsAndComposesEndpointURLParts() {
        // Empty input fills defaults but leaves host blank and composes to empty string
        let pveDefault = EndpointURLParts.parse("", defaultScheme: .https, defaultPort: "8006")
        #expect(pveDefault.scheme == .https)
        #expect(pveDefault.host == "")
        #expect(pveDefault.port == "8006")
        #expect(pveDefault.composedURLString(includePath: false) == "")

        var pveFilled = pveDefault
        pveFilled.host = "192.168.1.10"
        #expect(pveFilled.composedURLString(includePath: false) == "https://192.168.1.10:8006")

        // ARM endpoint defaults & IPv6 round-trip
        let armDefault = EndpointURLParts.parse("", defaultScheme: .http, defaultPort: "8080", defaultPath: "/json?mode=joblist")
        #expect(armDefault.scheme == .http)
        #expect(armDefault.host == "")
        #expect(armDefault.port == "8080")
        #expect(armDefault.path == "/json?mode=joblist")
        #expect(armDefault.composedURLString(includePath: true) == "")

        let armIPv6 = EndpointURLParts.parse("http://[fd7a:115c:a1e0::1]:8080/json?mode=joblist", defaultScheme: .http, defaultPort: "8080", defaultPath: "/json?mode=joblist")
        #expect(armIPv6.scheme == .http)
        #expect(armIPv6.host == "fd7a:115c:a1e0::1")
        #expect(armIPv6.port == "8080")
        #expect(armIPv6.path == "/json?mode=joblist")
        #expect(armIPv6.composedURLString(includePath: true) == "http://[fd7a:115c:a1e0::1]:8080/json?mode=joblist")
    }

    @Test("Splits and composes SSHTargetParts and SSHBackupTargetParts cleanly")
    func splitsAndComposesSSHTargetParts() {
        let emptySSH = SSHTargetParts.parse("", defaultUser: "root")
        #expect(emptySSH.user == "root")
        #expect(emptySSH.host == "")
        #expect(emptySSH.composedTarget() == "")

        let parsedSSH = SSHTargetParts.parse("logan@192.168.1.20")
        #expect(parsedSSH.user == "logan")
        #expect(parsedSSH.host == "192.168.1.20")
        #expect(parsedSSH.composedTarget() == "logan@192.168.1.20")

        let emptyBackup = SSHBackupTargetParts.parse("", defaultUser: "root", defaultRemotePath: "/mnt/backups/")
        #expect(emptyBackup.user == "root")
        #expect(emptyBackup.host == "")
        #expect(emptyBackup.remotePath == "/mnt/backups/")
        #expect(emptyBackup.composedTarget() == "")

        let parsedBackup = SSHBackupTargetParts.parse("logan@192.168.1.30:/tank/backups/")
        #expect(parsedBackup.user == "logan")
        #expect(parsedBackup.host == "192.168.1.30")
        #expect(parsedBackup.remotePath == "/tank/backups/")
        #expect(parsedBackup.composedTarget() == "logan@192.168.1.30:/tank/backups/")

        // Local SMB path should not pollute SSH backup host
        let smbIgnored = SSHBackupTargetParts.parse("/Volumes/Backups/Docs")
        #expect(smbIgnored.user == "root")
        #expect(smbIgnored.host == "")
        #expect(smbIgnored.remotePath == "/mnt/backups/")
    }

    @Test("Evaluates BackupScheduleConfig due windows and prevents duplicate runs")
    func evaluatesBackupScheduleWindows() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 6 // Sunday (weekday 1)
        comps.hour = 2
        comps.minute = 1
        comps.second = 30
        let now = cal.date(from: comps)!

        var daily = BackupScheduleConfig(frequency: .daily, hour: 2, minute: 0)
        #expect(daily.isDue(now: now, calendar: cal) == true)

        // Marking lastScheduledRunAt within the slot prevents duplicate firing
        daily.lastScheduledRunAt = now
        #expect(daily.isDue(now: now, calendar: cal) == false)

        // Outside the 5-minute grace window should not fire
        let later = now.addingTimeInterval(600)
        let freshDaily = BackupScheduleConfig(frequency: .daily, hour: 2, minute: 0)
        #expect(freshDaily.isDue(now: later, calendar: cal) == false)

        // Disabled schedule never fires
        let disabled = BackupScheduleConfig(frequency: .disabled, hour: 2, minute: 0)
        #expect(disabled.isDue(now: now, calendar: cal) == false)
        #expect(disabled.nextRunDate(after: now, calendar: cal) == nil)

        // Missed scheduled backup catch-up logic
        let morningWake = now.addingTimeInterval(6 * 3600) // 08:01:30 UTC (6 hours after 02:00 slot)
        let yesterday = now.addingTimeInterval(-24 * 3600)

        // 1. With catch-up enabled and a prior run yesterday -> catches up on today's missed 02:00 slot
        var catchUpAfterPrior = BackupScheduleConfig(
            frequency: .daily,
            hour: 2,
            minute: 0,
            lastScheduledRunAt: yesterday,
            runMissedOnWakeOrLaunch: true
        )
        if case .missedCatchUp(let missedSlot) = catchUpAfterPrior.dueReason(now: morningWake, calendar: cal) {
            #expect(cal.component(.hour, from: missedSlot) == 2)
            #expect(cal.component(.day, from: missedSlot) == 6)
        } else {
            Issue.record("Expected missedCatchUp reason after wake")
        }

        // Once caught up, does not fire again for the same slot
        catchUpAfterPrior.lastScheduledRunAt = morningWake
        #expect(catchUpAfterPrior.dueReason(now: morningWake.addingTimeInterval(600), calendar: cal) == nil)

        // 2. Newly armed AFTER today's 02:00 slot (e.g. enabled at 05:00) -> does NOT immediately misfire
        let newlyArmed = BackupScheduleConfig(
            frequency: .daily,
            hour: 2,
            minute: 0,
            lastScheduledRunAt: nil,
            runMissedOnWakeOrLaunch: true,
            scheduleEnabledAt: now.addingTimeInterval(3 * 3600)
        )
        #expect(newlyArmed.dueReason(now: morningWake, calendar: cal) == nil)

        // 3. Armed BEFORE today's 02:00 slot (e.g. enabled yesterday) with no prior run yet -> catches up
        let armedBeforeSlot = BackupScheduleConfig(
            frequency: .daily,
            hour: 2,
            minute: 0,
            lastScheduledRunAt: nil,
            runMissedOnWakeOrLaunch: true,
            scheduleEnabledAt: yesterday
        )
        if case .missedCatchUp = armedBeforeSlot.dueReason(now: morningWake, calendar: cal) {
            // Expected
        } else {
            Issue.record("Expected missedCatchUp when schedule was armed prior to the missed slot")
        }
    }

    @Test("Resolves module Web GUI, SSH SMB mount URLs, and default GitHub shortcut")
    func resolvesWebGUIAndShortcutDefaults() {
        var settings = AppSettings()
        #expect(settings.enableAdditionalShortcuts == true)
        #expect(settings.additionalShortcuts.count == 1)
        #expect(settings.additionalShortcuts[0].urlString == "https://github.com/LoganTCP/RackTray")

        settings.proxmoxHostURL = "https://192.168.1.10:8006"
        settings.ripperEndpointURL = "http://192.168.1.25:8080/json?mode=joblist"
        settings.handBrake.mode = .sshDocker
        settings.handBrake.sshTarget = "root@192.168.1.20"
        settings.offload.targetType = .ssh
        settings.offload.sshMountSMBEnabled = true
        settings.offload.sshSMBShareURL = "smb://192.168.1.30/Backups"

        #expect(settings.proxmoxWebGUIURL?.absoluteString == "https://192.168.1.10:8006")
        #expect(settings.armWebGUIURL?.absoluteString == "http://192.168.1.25:8080")
        #expect(settings.handBrakeWebGUIURL?.absoluteString == "http://192.168.1.20:5800")
        #expect(settings.offload.resolvedSSHSMBURL?.absoluteString == "smb://192.168.1.30/Backups")

        // Explicit HandBrake Web GUI override wins over auto-derived port 5800
        settings.handBrake.webGUIURL = "https://hb.homelab.local:5801"
        #expect(settings.handBrakeWebGUIURL?.absoluteString == "https://hb.homelab.local:5801")
    }
}
