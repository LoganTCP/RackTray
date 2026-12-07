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

    public init(
        enabled: Bool = false,
        size: DesktopWidgetSize = .medium,
        floatOnTop: Bool = false,
        locked: Bool = false,
        originX: Double? = nil,
        originY: Double? = nil
    ) {
        self.enabled = enabled
        self.size = size
        self.floatOnTop = floatOnTop
        self.locked = locked
        self.originX = originX
        self.originY = originY
    }
}

public struct AppSettings: Codable, Sendable, Equatable {
    // Module Visibility Toggles
    public var showProxmoxModule: Bool
    public var showRipperModule: Bool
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

    // Disc Ripper Monitor (ARM / Combined)
    public var ripperMode: RipperSourceMode
    public var ripperEndpointURL: String
    public var ripperLogPath: String
    public var ripperAllowSelfSignedCerts: Bool
    public var notifyOnRipCompletion: Bool

    // Separate HandBrake Server (optional — e.g. Docker container on Proxmox)
    public var handBrake: HandBrakeConfig

    // One-Way Folder Backup (rsync)
    public var offload: OffloadConfig
    public var notifyOnOffloadCompletion: Bool
    public var notifyOnMissedBackupCatchUp: Bool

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
        handBrake: HandBrakeConfig = HandBrakeConfig(),
        offload: OffloadConfig = OffloadConfig(),
        notifyOnOffloadCompletion: Bool = true,
        notifyOnMissedBackupCatchUp: Bool = true,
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
        self.handBrake = handBrake
        self.offload = offload
        self.notifyOnOffloadCompletion = notifyOnOffloadCompletion
        self.notifyOnMissedBackupCatchUp = notifyOnMissedBackupCatchUp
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

    // Resilient backward-compatible decoder so v1.0.x/v1.1.x/v1.2.x settings migrate seamlessly
    // AND hand-edit typos in an enum field (e.g. "themePreset": "default") fall back gracefully
    // without wiping the rest of the user's config.json!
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
        self.ripperMode = (try? c.decodeIfPresent(RipperSourceMode.self, forKey: .ripperMode)) ?? .httpEndpoint
        self.ripperEndpointURL = (try? c.decodeIfPresent(String.self, forKey: .ripperEndpointURL)) ?? ""
        self.ripperLogPath = (try? c.decodeIfPresent(String.self, forKey: .ripperLogPath)) ?? ""
        self.ripperAllowSelfSignedCerts = (try? c.decodeIfPresent(Bool.self, forKey: .ripperAllowSelfSignedCerts)) ?? false
        self.notifyOnRipCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnRipCompletion)) ?? true
        self.handBrake = (try? c.decodeIfPresent(HandBrakeConfig.self, forKey: .handBrake)) ?? HandBrakeConfig()
        self.offload = (try? c.decodeIfPresent(OffloadConfig.self, forKey: .offload)) ?? OffloadConfig()
        self.notifyOnOffloadCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnOffloadCompletion)) ?? true
        self.notifyOnMissedBackupCatchUp = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnMissedBackupCatchUp)) ?? true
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

        // Existing pre-v1.3.0 users who already configured a server shouldn't be forced through first-time onboarding
        let alreadyConfigured = !self.proxmoxHostURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !self.ripperEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !self.ripperLogPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            self.handBrake.isConfigured ||
            self.offload.isConfigured
        self.hasCompletedOnboarding = (try? c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding)) ?? alreadyConfigured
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

    public var isRipperConfigured: Bool {
        switch ripperMode {
        case .httpEndpoint:
            return !ripperEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .logFile:
            return !ripperLogPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public var isHandBrakeConfigured: Bool {
        handBrake.isConfigured
    }

    public var hasAnyVisibleModule: Bool {
        showProxmoxModule || showRipperModule || (showHandBrakeModule && handBrake.enabled) || showBackupModule
    }

    public var proxmoxWebGUIURL: URL? {
        let trimmed = proxmoxHostURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        return URL(string: normalized)
    }

    public var armWebGUIURL: URL? {
        guard ripperMode == .httpEndpoint else { return nil }
        let trimmed = ripperEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = EndpointURLParts.parse(trimmed, defaultScheme: .http, defaultPort: "8080", defaultPath: "")
        let base = parts.composedURLString(includePath: false)
        return base.isEmpty ? nil : URL(string: base)
    }

    public var handBrakeWebGUIURL: URL? {
        handBrake.resolvedWebGUIURL
    }
}
