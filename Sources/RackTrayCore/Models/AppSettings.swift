import CoreGraphics
import Foundation

public enum DesktopWidgetSize: String, Codable, Sendable, CaseIterable, Identifiable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    public var dimensions: (width: Double, height: Double) {
        switch self {
        case .small: return (178, 178)
        case .medium: return (360, 178)
        case .large: return (360, 356)
        }
    }
}

public struct DesktopWidgetConfig: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var size: DesktopWidgetSize
    public var floatOnTop: Bool
    public var locked: Bool
    public var originX: Double?
    public var originY: Double?
    /// Normalized position (`0.0...1.0`) within the screen's `visibleFrame` travel range
    /// (`0.0` = left/bottom edge, `1.0` = right/top edge) so the widget stays anchored
    /// proportionally across laptop screens and external 4K monitors.
    public var relativeX: Double?
    public var relativeY: Double?
    /// Optional localized name of the screen the user dragged the widget onto.
    public var preferredScreenName: String?

    public init(
        enabled: Bool = false,
        size: DesktopWidgetSize = .medium,
        floatOnTop: Bool = false,
        locked: Bool = false,
        originX: Double? = nil,
        originY: Double? = nil,
        relativeX: Double? = nil,
        relativeY: Double? = nil,
        preferredScreenName: String? = nil
    ) {
        self.enabled = enabled
        self.size = size
        self.floatOnTop = floatOnTop
        self.locked = locked
        self.originX = originX
        self.originY = originY
        self.relativeX = relativeX
        self.relativeY = relativeY
        self.preferredScreenName = preferredScreenName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        self.size = (try? c.decodeIfPresent(DesktopWidgetSize.self, forKey: .size)) ?? .medium
        self.floatOnTop = (try? c.decodeIfPresent(Bool.self, forKey: .floatOnTop)) ?? false
        self.locked = (try? c.decodeIfPresent(Bool.self, forKey: .locked)) ?? false
        self.originX = try? c.decodeIfPresent(Double.self, forKey: .originX)
        self.originY = try? c.decodeIfPresent(Double.self, forKey: .originY)
        self.relativeX = try? c.decodeIfPresent(Double.self, forKey: .relativeX)
        self.relativeY = try? c.decodeIfPresent(Double.self, forKey: .relativeY)
        self.preferredScreenName = try? c.decodeIfPresent(String.self, forKey: .preferredScreenName)
    }
}

/// Pure normalized coordinate math for keeping the Desktop Glass Widget proportionally positioned
/// across laptop displays and external 4K monitors without AppKit bottom-left coordinate drift.
public enum DesktopWidgetPositioning {
    public static func normalizedPosition(
        forFrame frame: CGRect,
        inVisibleFrame visible: CGRect
    ) -> (relativeX: Double, relativeY: Double) {
        let travelW = max(visible.width - frame.width, 0)
        let travelH = max(visible.height - frame.height, 0)
        let rx: Double
        if travelW > 0.5 {
            rx = min(max(Double((frame.origin.x - visible.minX) / travelW), 0.0), 1.0)
        } else {
            rx = 0.5
        }
        let ry: Double
        if travelH > 0.5 {
            ry = min(max(Double((frame.origin.y - visible.minY) / travelH), 0.0), 1.0)
        } else {
            ry = 0.5
        }
        return (rx, ry)
    }

    public static func resolvedOrigin(
        forSize size: CGSize,
        inVisibleFrame visible: CGRect,
        relativeX: Double,
        relativeY: Double
    ) -> CGPoint {
        let clampedRX = min(max(relativeX, 0.0), 1.0)
        let clampedRY = min(max(relativeY, 0.0), 1.0)
        let travelW = max(visible.width - size.width, 0)
        let travelH = max(visible.height - size.height, 0)
        let rawX = (visible.minX + CGFloat(clampedRX) * travelW).rounded()
        let rawY = (visible.minY + CGFloat(clampedRY) * travelH).rounded()
        let clampedX = min(max(rawX, visible.minX), max(visible.minX, visible.maxX - size.width))
        let clampedY = min(max(rawY, visible.minY), max(visible.minY, visible.maxY - size.height))
        return CGPoint(x: clampedX, y: clampedY)
    }

    public static func defaultTopRightOrigin(
        forSize size: CGSize,
        inVisibleFrame visible: CGRect,
        margin: CGFloat = 24
    ) -> CGPoint {
        let rawX = visible.maxX - size.width - margin
        let rawY = visible.maxY - size.height - margin
        let clampedX = min(max(rawX, visible.minX), max(visible.minX, visible.maxX - size.width))
        let clampedY = min(max(rawY, visible.minY), max(visible.minY, visible.maxY - size.height))
        return CGPoint(x: clampedX.rounded(), y: clampedY.rounded())
    }
}

public struct AppSettings: Codable, Sendable, Equatable {
    // Module Visibility Toggles
    public var showProxmoxModule: Bool
    public var showRipperModule: Bool
    public var showEngramModule: Bool
    public var showHandBrakeModule: Bool
    public var showBackupModule: Bool

    // Proxmox VE
    public var proxmoxHostURL: String
    public var proxmoxNodeName: String
    /// Format: user@realm!tokenid (secret stored separately in Keychain)
    public var proxmoxTokenID: String
    public var allowSelfSignedCerts: Bool
    public var watchedContainersCSV: String
    /// Opt-in LXC Start/Stop/Restart actions (requires VM.PowerMgmt)
    public var enableProxmoxLXCActions: Bool
    /// Opt-in Node Shutdown/Restart actions (requires Sys.PowerMgmt)
    public var enableProxmoxNodeActions: Bool

    // Additional Shortcuts Bar (top of HUD, up to 10 browser links)
    public var enableAdditionalShortcuts: Bool
    public var additionalShortcuts: [AdditionalShortcut]

    // Legacy single-instance ARM fields (kept in sync with primary ARM instance for backward compatibility)
    public var ripperMode: RipperSourceMode
    public var ripperEndpointURL: String
    public var ripperLogPath: String
    public var ripperAllowSelfSignedCerts: Bool
    public var notifyOnRipCompletion: Bool

    // Multi-instance ARM Rippers (v1.7.0)
    public var armInstances: [ARMInstanceConfig]

    // Multi-instance Engram Rippers (v1.7.0)
    public var engramInstances: [EngramInstanceConfig]

    // Legacy single-instance HandBrake (kept in sync with primary HandBrake instance)
    public var handBrake: HandBrakeConfig

    // Multi-instance HandBrake Servers (v1.7.0)
    public var handBrakeInstances: [HandBrakeInstanceConfig]

    // Legacy single-instance Folder Backup (kept in sync with primary backup profile)
    public var offload: OffloadConfig
    public var notifyOnOffloadCompletion: Bool
    public var notifyOnMissedBackupCatchUp: Bool

    // Multiple Folder Backup Profiles (v1.7.0)
    public var backupProfiles: [BackupProfileConfig]

    // Automatic App Updates (v1.5.0)
    public var checkForUpdatesOnStart: Bool
    public var automaticallyInstallUpdates: Bool

    // General & Popover Layout
    public var pollIntervalSeconds: Double
    public var demoModeEnabled: Bool
    public var popoverWidth: Double
    /// 0 means auto-fit all visible modules without scrolling; > 0 uses the user's custom dragged height.
    public var popoverHeight: Double

    // Look & Feel (v1.3.0)
    public var themePreset: AppThemePreset
    public var appearanceMode: AppAppearanceMode
    public var menuBarIcon: MenuBarIconOption
    public var customTheme: CustomThemeConfig
    public var hasCompletedOnboarding: Bool

    // Built-in Desktop Glass Widget
    public var desktopWidget: DesktopWidgetConfig

    public init(
        showProxmoxModule: Bool = true,
        showRipperModule: Bool = true,
        showEngramModule: Bool = false,
        showHandBrakeModule: Bool = true,
        showBackupModule: Bool = true,
        proxmoxHostURL: String = "",
        proxmoxNodeName: String = "",
        proxmoxTokenID: String = "",
        allowSelfSignedCerts: Bool = true,
        watchedContainersCSV: String = "Jellyfin, Nginx, Portainer",
        enableProxmoxLXCActions: Bool = false,
        enableProxmoxNodeActions: Bool = false,
        enableAdditionalShortcuts: Bool = true,
        additionalShortcuts: [AdditionalShortcut] = [AdditionalShortcut.defaultGitHubShortcut()],
        ripperMode: RipperSourceMode = .httpEndpoint,
        ripperEndpointURL: String = "",
        ripperLogPath: String = "",
        ripperAllowSelfSignedCerts: Bool = false,
        notifyOnRipCompletion: Bool = true,
        armInstances: [ARMInstanceConfig]? = nil,
        engramInstances: [EngramInstanceConfig] = [],
        handBrake: HandBrakeConfig = HandBrakeConfig(),
        handBrakeInstances: [HandBrakeInstanceConfig]? = nil,
        offload: OffloadConfig = OffloadConfig(),
        notifyOnOffloadCompletion: Bool = true,
        notifyOnMissedBackupCatchUp: Bool = true,
        backupProfiles: [BackupProfileConfig]? = nil,
        checkForUpdatesOnStart: Bool = true,
        automaticallyInstallUpdates: Bool = false,
        pollIntervalSeconds: Double = 10.0,
        demoModeEnabled: Bool = false,
        popoverWidth: Double = 412.0,
        popoverHeight: Double = 0.0,
        themePreset: AppThemePreset = .tahoeSunset,
        appearanceMode: AppAppearanceMode = .system,
        menuBarIcon: MenuBarIconOption = .serverRack,
        customTheme: CustomThemeConfig = CustomThemeConfig(),
        hasCompletedOnboarding: Bool = false,
        desktopWidget: DesktopWidgetConfig = DesktopWidgetConfig()
    ) {
        self.showProxmoxModule = showProxmoxModule
        self.showRipperModule = showRipperModule
        self.showEngramModule = showEngramModule
        self.showHandBrakeModule = showHandBrakeModule
        self.showBackupModule = showBackupModule
        self.proxmoxHostURL = proxmoxHostURL
        self.proxmoxNodeName = proxmoxNodeName
        self.proxmoxTokenID = proxmoxTokenID
        self.allowSelfSignedCerts = allowSelfSignedCerts
        self.watchedContainersCSV = watchedContainersCSV
        self.enableProxmoxLXCActions = enableProxmoxLXCActions
        self.enableProxmoxNodeActions = enableProxmoxNodeActions
        self.enableAdditionalShortcuts = enableAdditionalShortcuts
        self.additionalShortcuts = Array(additionalShortcuts.prefix(AdditionalShortcut.maxCount))
        self.ripperMode = ripperMode
        self.ripperEndpointURL = ripperEndpointURL
        self.ripperLogPath = ripperLogPath
        self.ripperAllowSelfSignedCerts = ripperAllowSelfSignedCerts
        self.notifyOnRipCompletion = notifyOnRipCompletion
        self.armInstances = armInstances ?? [
            ARMInstanceConfig(
                id: ARMInstanceConfig.legacyMigratedID,
                name: "ARM Ripper",
                enabled: true,
                mode: ripperMode,
                endpointURL: ripperEndpointURL,
                logPath: ripperLogPath,
                allowSelfSignedCerts: ripperAllowSelfSignedCerts,
                notifyOnCompletion: notifyOnRipCompletion
            )
        ]
        self.engramInstances = engramInstances
        self.handBrake = handBrake
        self.handBrakeInstances = handBrakeInstances ?? (
            handBrake.enabled || !handBrake.sshTarget.isEmpty || !handBrake.endpointURL.isEmpty || !handBrake.logPath.isEmpty
                ? [HandBrakeInstanceConfig(from: handBrake, id: HandBrakeInstanceConfig.legacyMigratedID, name: "HandBrake")]
                : []
        )
        self.offload = offload
        self.notifyOnOffloadCompletion = notifyOnOffloadCompletion
        self.notifyOnMissedBackupCatchUp = notifyOnMissedBackupCatchUp
        self.backupProfiles = backupProfiles ?? [
            BackupProfileConfig(
                id: BackupProfileConfig.legacyMigratedID,
                name: "Primary Backup",
                enabled: true,
                config: offload,
                notifyOnCompletion: notifyOnOffloadCompletion,
                notifyOnMissedCatchUp: notifyOnMissedBackupCatchUp
            )
        ]
        self.checkForUpdatesOnStart = checkForUpdatesOnStart
        self.automaticallyInstallUpdates = automaticallyInstallUpdates
        self.pollIntervalSeconds = pollIntervalSeconds
        self.demoModeEnabled = demoModeEnabled
        self.popoverWidth = popoverWidth
        self.popoverHeight = popoverHeight
        self.themePreset = themePreset
        self.appearanceMode = appearanceMode
        self.menuBarIcon = menuBarIcon
        self.customTheme = customTheme
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.desktopWidget = desktopWidget
    }

    // Resilient backward-compatible decoder so v1.0.x–v1.6.x settings migrate seamlessly into v1.7.0
    // multi-instance arrays AND hand-edit typos in an enum field fall back gracefully without wiping config.json.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.showProxmoxModule = (try? c.decodeIfPresent(Bool.self, forKey: .showProxmoxModule)) ?? true
        self.showRipperModule = (try? c.decodeIfPresent(Bool.self, forKey: .showRipperModule)) ?? true
        self.showHandBrakeModule = (try? c.decodeIfPresent(Bool.self, forKey: .showHandBrakeModule)) ?? true
        self.showBackupModule = (try? c.decodeIfPresent(Bool.self, forKey: .showBackupModule)) ?? true
        self.proxmoxHostURL = (try? c.decodeIfPresent(String.self, forKey: .proxmoxHostURL)) ?? ""
        self.proxmoxNodeName = (try? c.decodeIfPresent(String.self, forKey: .proxmoxNodeName)) ?? ""
        self.proxmoxTokenID = (try? c.decodeIfPresent(String.self, forKey: .proxmoxTokenID)) ?? ""
        self.allowSelfSignedCerts = (try? c.decodeIfPresent(Bool.self, forKey: .allowSelfSignedCerts)) ?? true
        self.watchedContainersCSV = (try? c.decodeIfPresent(String.self, forKey: .watchedContainersCSV)) ?? "Jellyfin, Nginx, Portainer"
        self.enableProxmoxLXCActions = (try? c.decodeIfPresent(Bool.self, forKey: .enableProxmoxLXCActions)) ?? false
        self.enableProxmoxNodeActions = (try? c.decodeIfPresent(Bool.self, forKey: .enableProxmoxNodeActions)) ?? false
        self.enableAdditionalShortcuts = (try? c.decodeIfPresent(Bool.self, forKey: .enableAdditionalShortcuts)) ?? true
        if let decodedShortcuts = try? c.decodeIfPresent([AdditionalShortcut].self, forKey: .additionalShortcuts) {
            self.additionalShortcuts = Array(decodedShortcuts.prefix(AdditionalShortcut.maxCount))
        } else {
            self.additionalShortcuts = [AdditionalShortcut.defaultGitHubShortcut()]
        }

        // Legacy ARM
        self.ripperMode = (try? c.decodeIfPresent(RipperSourceMode.self, forKey: .ripperMode)) ?? .httpEndpoint
        self.ripperEndpointURL = (try? c.decodeIfPresent(String.self, forKey: .ripperEndpointURL)) ?? ""
        self.ripperLogPath = (try? c.decodeIfPresent(String.self, forKey: .ripperLogPath)) ?? ""
        self.ripperAllowSelfSignedCerts = (try? c.decodeIfPresent(Bool.self, forKey: .ripperAllowSelfSignedCerts)) ?? false
        self.notifyOnRipCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnRipCompletion)) ?? true

        if let decodedARM = try? c.decodeIfPresent([ARMInstanceConfig].self, forKey: .armInstances) {
            self.armInstances = decodedARM
        } else {
            // Migrate v1.6.x single ARM config into primary instance
            self.armInstances = [
                ARMInstanceConfig(
                    id: ARMInstanceConfig.legacyMigratedID,
                    name: "ARM Ripper",
                    enabled: true,
                    mode: self.ripperMode,
                    endpointURL: self.ripperEndpointURL,
                    logPath: self.ripperLogPath,
                    allowSelfSignedCerts: self.ripperAllowSelfSignedCerts,
                    notifyOnCompletion: self.notifyOnRipCompletion
                )
            ]
        }

        // Engram (new in v1.7.0)
        self.engramInstances = (try? c.decodeIfPresent([EngramInstanceConfig].self, forKey: .engramInstances)) ?? []
        let hasAnyEngram = !self.engramInstances.isEmpty
        self.showEngramModule = (try? c.decodeIfPresent(Bool.self, forKey: .showEngramModule)) ?? hasAnyEngram

        // Legacy & Multi HandBrake
        self.handBrake = (try? c.decodeIfPresent(HandBrakeConfig.self, forKey: .handBrake)) ?? HandBrakeConfig()
        if let decodedHB = try? c.decodeIfPresent([HandBrakeInstanceConfig].self, forKey: .handBrakeInstances) {
            self.handBrakeInstances = decodedHB
        } else if self.handBrake.enabled || !self.handBrake.sshTarget.isEmpty || !self.handBrake.endpointURL.isEmpty || !self.handBrake.logPath.isEmpty {
            self.handBrakeInstances = [
                HandBrakeInstanceConfig(from: self.handBrake, id: HandBrakeInstanceConfig.legacyMigratedID, name: "HandBrake")
            ]
        } else {
            self.handBrakeInstances = []
        }

        // Legacy & Multi Folder Backup Profiles
        self.offload = (try? c.decodeIfPresent(OffloadConfig.self, forKey: .offload)) ?? OffloadConfig()
        self.notifyOnOffloadCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnOffloadCompletion)) ?? true
        self.notifyOnMissedBackupCatchUp = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnMissedBackupCatchUp)) ?? true
        if let decodedProfiles = try? c.decodeIfPresent([BackupProfileConfig].self, forKey: .backupProfiles) {
            self.backupProfiles = decodedProfiles
        } else {
            self.backupProfiles = [
                BackupProfileConfig(
                    id: BackupProfileConfig.legacyMigratedID,
                    name: "Primary Backup",
                    enabled: true,
                    config: self.offload,
                    notifyOnCompletion: self.notifyOnOffloadCompletion,
                    notifyOnMissedCatchUp: self.notifyOnMissedBackupCatchUp
                )
            ]
        }

        self.checkForUpdatesOnStart = (try? c.decodeIfPresent(Bool.self, forKey: .checkForUpdatesOnStart)) ?? true
        self.automaticallyInstallUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .automaticallyInstallUpdates)) ?? false
        self.pollIntervalSeconds = (try? c.decodeIfPresent(Double.self, forKey: .pollIntervalSeconds)) ?? 10.0
        self.demoModeEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .demoModeEnabled)) ?? false
        self.popoverWidth = (try? c.decodeIfPresent(Double.self, forKey: .popoverWidth)) ?? 412.0
        self.popoverHeight = (try? c.decodeIfPresent(Double.self, forKey: .popoverHeight)) ?? 0.0
        self.themePreset = (try? c.decodeIfPresent(AppThemePreset.self, forKey: .themePreset)) ?? .tahoeSunset
        self.appearanceMode = (try? c.decodeIfPresent(AppAppearanceMode.self, forKey: .appearanceMode)) ?? .system
        self.menuBarIcon = (try? c.decodeIfPresent(MenuBarIconOption.self, forKey: .menuBarIcon)) ?? .serverRack
        self.customTheme = (try? c.decodeIfPresent(CustomThemeConfig.self, forKey: .customTheme)) ?? CustomThemeConfig()
        self.desktopWidget = (try? c.decodeIfPresent(DesktopWidgetConfig.self, forKey: .desktopWidget)) ?? DesktopWidgetConfig()

        // Existing users who already configured a server shouldn't be forced through first-time onboarding
        let alreadyConfigured = !self.proxmoxHostURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            self.armInstances.contains(where: \.isConfigured) ||
            self.engramInstances.contains(where: \.isConfigured) ||
            self.handBrakeInstances.contains(where: \.isConfigured) ||
            self.backupProfiles.contains(where: \.isConfigured)
        self.hasCompletedOnboarding = (try? c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding)) ?? alreadyConfigured
    }

    /// Keeps legacy single-instance fields mirrored from the first entry in each multi-instance array
    /// so any external tools or older helpers reading `config.json` see consistent primary values.
    public mutating func syncLegacyMirrorFields() {
        if let firstARM = armInstances.first {
            ripperMode = firstARM.mode
            ripperEndpointURL = firstARM.endpointURL
            ripperLogPath = firstARM.logPath
            ripperAllowSelfSignedCerts = firstARM.allowSelfSignedCerts
            notifyOnRipCompletion = firstARM.notifyOnCompletion
        }
        if let firstHB = handBrakeInstances.first {
            handBrake = firstHB.asHandBrakeConfig
        } else {
            handBrake.enabled = false
        }
        if let firstBackup = backupProfiles.first {
            offload = firstBackup.config
            notifyOnOffloadCompletion = firstBackup.notifyOnCompletion
            notifyOnMissedBackupCatchUp = firstBackup.notifyOnMissedCatchUp
        }
    }

    public var watchedContainerNames: [String] {
        watchedContainersCSV
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public var isProxmoxConfigured: Bool {
        !proxmoxHostURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !proxmoxTokenID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var enabledARMInstances: [ARMInstanceConfig] {
        armInstances.filter(\.enabled)
    }

    public var enabledEngramInstances: [EngramInstanceConfig] {
        engramInstances.filter(\.enabled)
    }

    public var enabledHandBrakeInstances: [HandBrakeInstanceConfig] {
        handBrakeInstances.filter(\.enabled)
    }

    public var enabledBackupProfiles: [BackupProfileConfig] {
        backupProfiles.filter(\.enabled)
    }

    public var isRipperConfigured: Bool {
        armInstances.contains(where: \.isConfigured)
    }

    public var isEngramConfigured: Bool {
        engramInstances.contains(where: \.isConfigured)
    }

    public var isHandBrakeConfigured: Bool {
        handBrakeInstances.contains(where: \.isConfigured)
    }

    public var isAnyBackupConfigured: Bool {
        backupProfiles.contains(where: \.isConfigured)
    }

    public var hasAnyEnabledHandBrake: Bool {
        !enabledHandBrakeInstances.isEmpty || handBrake.enabled
    }

    public var hasAnyVisibleModule: Bool {
        showProxmoxModule
            || showRipperModule
            || showEngramModule
            || (showHandBrakeModule && hasAnyEnabledHandBrake)
            || showBackupModule
    }

    public var proxmoxWebGUIURL: URL? {
        let trimmed = proxmoxHostURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        return URL(string: normalized)
    }

    public var armWebGUIURL: URL? {
        if let firstURL = enabledARMInstances.compactMap(\.resolvedWebGUIURL).first {
            return firstURL
        }
        guard ripperMode == .httpEndpoint else { return nil }
        let trimmed = ripperEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = EndpointURLParts.parse(trimmed, defaultScheme: .http, defaultPort: "8080", defaultPath: "")
        let base = parts.composedURLString(includePath: false)
        return base.isEmpty ? nil : URL(string: base)
    }

    public var handBrakeWebGUIURL: URL? {
        enabledHandBrakeInstances.compactMap(\.resolvedWebGUIURL).first ?? handBrake.resolvedWebGUIURL
    }
}
