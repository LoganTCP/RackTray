import AppKit
import Foundation
import Observation
import RackTrayCore
import SwiftUI

@MainActor
@Observable
public final class HUDViewModel {
    // MARK: - Navigation & UI State

    public enum ActiveTab: String, Equatable {
        case dashboard
        case settings
    }

    public var activeTab: ActiveTab = .dashboard
    public var showAllContainers: Bool = false
    public var showRsyncLog: Bool = false
    public var expandedRsyncLogProfileIDs: Set<UUID> = []

    // MARK: - Settings & Secrets

    public var settings: AppSettings
    public var proxmoxEndpoint: EndpointURLParts {
        didSet { syncProxmoxEndpointToSettings() }
    }
    // Primary-instance endpoint helpers (used by Onboarding Wizard)
    public var armEndpoint: EndpointURLParts {
        didSet { syncARMEndpointToSettings() }
    }
    public var handBrakeHTTPEndpoint: EndpointURLParts {
        didSet { syncHandBrakeHTTPEndpointToSettings() }
    }
    public var handBrakeSSHEndpoint: SSHTargetParts {
        didSet { syncHandBrakeSSHEndpointToSettings() }
    }
    public var backupSSHEndpoint: SSHBackupTargetParts {
        didSet { syncBackupSSHEndpointToSettings() }
    }

    public var proxmoxTokenSecret: String = ""
    public var ripperAPIKey: String = ""
    public var handBrakeAPIKey: String = ""
    public var armAPIKeys: [UUID: String] = [:]
    public var engramAPIKeys: [UUID: String] = [:]
    public var handBrakeAPIKeys: [UUID: String] = [:]

    public var settingsBannerMessage: String?
    public var settingsBannerIsError: Bool = false

    // MARK: - Telemetry State

    public var proxmoxSnapshot: ProxmoxSnapshot?
    public var proxmoxError: String?
    public var isRefreshingProxmox: Bool = false
    /// Active selected node name in multi-node Proxmox clusters (or Demo Mode).
    public var selectedProxmoxNode: String = ""
    public var busyContainerVMIDs: Set<Int> = []
    public var isRunningNodePowerAction: Bool = false
    public var proxmoxActionMessage: String?
    public var proxmoxActionIsError: Bool = false

    // Multi-Instance ARM Telemetry
    public var armSnapshots: [UUID: RipperSnapshot] = [:]
    public var armErrors: [UUID: String] = [:]
    public var refreshingARMIDs: Set<UUID> = []

    // Multi-Instance Engram Telemetry
    public var engramSnapshots: [UUID: EngramSnapshot] = [:]
    public var engramErrors: [UUID: String] = [:]
    public var refreshingEngramIDs: Set<UUID> = []

    // Multi-Instance HandBrake Telemetry
    public var handBrakeSnapshots: [UUID: RipperSnapshot] = [:]
    public var handBrakeErrors: [UUID: String] = [:]
    public var refreshingHandBrakeIDs: Set<UUID> = []

    // Multi-Profile Folder Backup Telemetry
    public var backupStates: [UUID: OffloadRunState] = [:]
    public var activeBackupModes: [UUID: OffloadTransferMode] = [:]
    public var backupQuickActionErrors: [UUID: String] = [:]
    public var shortcutActionError: String?

    // MARK: - App Updates State

    public var updateState: AppUpdateState = .idle
    public var lastUpdateCheckAt: Date?
    private var lastNotifiedUpdateVersion: AppVersion?

    // MARK: - Additional Shortcuts Favicon Cache

    public var faviconImages: [UUID: NSImage] = [:]
    private var loadingFaviconIDs: Set<UUID> = []

    // MARK: - Test Action Feedback

    public var isTestingProxmox: Bool = false
    public var proxmoxTestResultMessage: String?
    public var proxmoxTestSucceeded: Bool = false

    public var isTestingARM: Bool = false
    public var armTestResultMessage: String?
    public var armTestSucceeded: Bool = false

    public var isTestingHandBrake: Bool = false
    public var handBrakeTestResultMessage: String?
    public var handBrakeTestSucceeded: Bool = false

    /// Per-instance connection test feedback for multi-instance Settings drill-down editors.
    public var testingInstanceIDs: Set<UUID> = []
    public var instanceTestSucceeded: [UUID: Bool] = [:]
    public var instanceTestMessages: [UUID: String] = [:]

    public var notificationTestFeedback: String?

    // MARK: - Login Item State

    public var startAtLogin: Bool = false
    public var loginItemFeedback: String?

    // MARK: - Popover Host Callbacks (wired by RackTrayAppDelegate)

    public var onPopoverSizeChange: ((CGSize) -> Void)?
    public var onGetCurrentPopoverSize: (() -> CGSize)?
    public var onRequestAutoFit: (() -> Void)?
    public var onResetPopoverSize: (() -> Void)?
    public var onModalPickerStateChange: ((Bool) -> Void)?
    public var onDesktopWidgetChanged: (() -> Void)?
    public var onDesktopWidgetDragStart: (() -> Void)?
    public var onDesktopWidgetDragMove: ((CGFloat, CGFloat) -> Void)?
    public var onDesktopWidgetDragEnd: (() -> Void)?
    public var onLookAndFeelChanged: (() -> Void)?
    public var onRequestOpenWizard: (() -> Void)?
    public var onRequestOpenPopover: (() -> Void)?
    public var onRequestClosePopover: (() -> Void)?
    public var onRequestOpenSettings: ((SettingsSection?) -> Void)?
    public var onContentIdealHeightChange: ((CGFloat) -> Void)?

    // MARK: - Services

    private let settingsStore: SettingsStore
    private let proxmoxService = ProxmoxService()
    private let ripperService = RipperMonitorService()
    private let engramService = EngramMonitorService()
    private let handBrakeService = HandBrakeMonitorService()
    private var offloadServices: [UUID: RsyncOffloadService] = [:]
    private let notificationService = NotificationService()
    private let loginItemService = LoginItemService()
    private let faviconService = FaviconService()
    private let smbMountService = SMBMountService()
    private let updateService = AppUpdateService()

    private var pollingTask: Task<Void, Never>?
    private var offloadTasks: [UUID: Task<Void, Never>] = [:]
    private var backupScheduleTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    public init(settingsStore: SettingsStore = SettingsStore()) {
        self.settingsStore = settingsStore
        let loaded = settingsStore.loadSettings()
        self.settings = loaded

        let firstARM = loaded.armInstances.first
        let firstHB = loaded.handBrakeInstances.first
        let firstBackup = loaded.backupProfiles.first

        self.proxmoxEndpoint = EndpointURLParts.parse(
            loaded.proxmoxHostURL,
            defaultScheme: .https,
            defaultPort: "8006",
            defaultPath: ""
        )
        self.armEndpoint = EndpointURLParts.parse(
            firstARM?.endpointURL ?? loaded.ripperEndpointURL,
            defaultScheme: .http,
            defaultPort: "8080",
            defaultPath: "/json?mode=joblist"
        )
        self.handBrakeHTTPEndpoint = EndpointURLParts.parse(
            firstHB?.endpointURL ?? loaded.handBrake.endpointURL,
            defaultScheme: .http,
            defaultPort: "5800",
            defaultPath: "/status"
        )
        self.handBrakeSSHEndpoint = SSHTargetParts.parse(
            firstHB?.sshTarget ?? loaded.handBrake.sshTarget,
            defaultUser: "root"
        )
        let primaryOffload = firstBackup?.config ?? loaded.offload
        self.backupSSHEndpoint = SSHBackupTargetParts.parse(
            primaryOffload.targetType == .ssh ? primaryOffload.destinationTarget : "",
            defaultUser: "root",
            defaultRemotePath: "/mnt/backups/"
        )

        self.proxmoxTokenSecret = (try? settingsStore.loadProxmoxTokenSecret()) ?? ""
        self.ripperAPIKey = (try? settingsStore.loadRipperAPIKey()) ?? ""
        self.handBrakeAPIKey = (try? settingsStore.loadHandBrakeAPIKey()) ?? ""

        for instance in loaded.armInstances {
            let fallback = instance.id == ARMInstanceConfig.legacyMigratedID
            self.armAPIKeys[instance.id] = (try? settingsStore.loadARMAPIKey(for: instance.id, fallbackToLegacy: fallback)) ?? ""
        }
        for instance in loaded.engramInstances {
            self.engramAPIKeys[instance.id] = (try? settingsStore.loadEngramAPIKey(for: instance.id)) ?? ""
        }
        for instance in loaded.handBrakeInstances {
            let fallback = instance.id == HandBrakeInstanceConfig.legacyMigratedID
            self.handBrakeAPIKeys[instance.id] = (try? settingsStore.loadHandBrakeAPIKey(for: instance.id, fallbackToLegacy: fallback)) ?? ""
        }

        self.startAtLogin = loginItemService.isEnabled
        self.loginItemFeedback = loginItemService.statusNote
    }

    // MARK: - Single-Instance Compatibility Accessors

    public var ripperSnapshot: RipperSnapshot? {
        if let first = settings.enabledARMInstances.first, let snap = armSnapshots[first.id] {
            return snap
        }
        return armSnapshots.values.first
    }

    public var ripperError: String? {
        if let first = settings.enabledARMInstances.first {
            return armErrors[first.id]
        }
        return armErrors.values.first
    }

    public var isRefreshingRipper: Bool {
        !refreshingARMIDs.isEmpty
    }

    public var isRefreshingEngram: Bool {
        !refreshingEngramIDs.isEmpty
    }

    public var handBrakeSnapshot: RipperSnapshot? {
        if let first = settings.enabledHandBrakeInstances.first, let snap = handBrakeSnapshots[first.id] {
            return snap
        }
        return handBrakeSnapshots.values.first
    }

    public var handBrakeError: String? {
        if let first = settings.enabledHandBrakeInstances.first {
            return handBrakeErrors[first.id]
        }
        return handBrakeErrors.values.first
    }

    public var isRefreshingHandBrake: Bool {
        !refreshingHandBrakeIDs.isEmpty
    }

    public var primaryBackupProfileID: UUID {
        settings.backupProfiles.first?.id ?? BackupProfileConfig.legacyMigratedID
    }

    public var offloadState: OffloadRunState {
        if let running = backupStates.values.first(where: \.isRunning) {
            return running
        }
        return backupStates[primaryBackupProfileID] ?? .idle
    }

    public var activeOffloadMode: OffloadTransferMode {
        activeBackupModes[primaryBackupProfileID] ?? .oneWayBackup
    }

    public var backupQuickActionError: String? {
        backupQuickActionErrors[primaryBackupProfileID]
    }

    // MARK: - Primary Endpoint Sync Helpers (Onboarding Compatibility)

    public func syncProxmoxEndpointToSettings() {
        settings.proxmoxHostURL = proxmoxEndpoint.composedURLString(includePath: false)
    }

    public func syncARMEndpointToSettings() {
        let composed = armEndpoint.composedURLString(includePath: true)
        settings.ripperEndpointURL = composed
        if settings.armInstances.isEmpty {
            settings.armInstances.append(ARMInstanceConfig(
                id: ARMInstanceConfig.legacyMigratedID,
                name: "ARM Ripper",
                enabled: true,
                mode: settings.ripperMode,
                endpointURL: composed,
                logPath: settings.ripperLogPath,
                allowSelfSignedCerts: settings.ripperAllowSelfSignedCerts,
                notifyOnCompletion: settings.notifyOnRipCompletion
            ))
        } else {
            settings.armInstances[0].mode = settings.ripperMode
            settings.armInstances[0].endpointURL = composed
            settings.armInstances[0].logPath = settings.ripperLogPath
            settings.armInstances[0].allowSelfSignedCerts = settings.ripperAllowSelfSignedCerts
            settings.armInstances[0].notifyOnCompletion = settings.notifyOnRipCompletion
        }
        armAPIKeys[settings.armInstances[0].id] = ripperAPIKey
    }

    public func syncHandBrakeHTTPEndpointToSettings() {
        let composed = handBrakeHTTPEndpoint.composedURLString(includePath: true)
        settings.handBrake.endpointURL = composed
        syncLegacyHandBrakeIntoFirstInstance()
    }

    public func syncHandBrakeSSHEndpointToSettings() {
        let composed = handBrakeSSHEndpoint.composedTarget()
        settings.handBrake.sshTarget = composed
        syncLegacyHandBrakeIntoFirstInstance()
    }

    private func syncLegacyHandBrakeIntoFirstInstance() {
        if settings.handBrakeInstances.isEmpty {
            if settings.handBrake.enabled || !settings.handBrake.sshTarget.isEmpty || !settings.handBrake.endpointURL.isEmpty || !settings.handBrake.logPath.isEmpty {
                let inst = HandBrakeInstanceConfig(from: settings.handBrake, id: HandBrakeInstanceConfig.legacyMigratedID, name: "HandBrake")
                settings.handBrakeInstances.append(inst)
                handBrakeAPIKeys[inst.id] = handBrakeAPIKey
            }
        } else {
            let existing = settings.handBrakeInstances[0]
            settings.handBrakeInstances[0] = HandBrakeInstanceConfig(from: settings.handBrake, id: existing.id, name: existing.name)
            handBrakeAPIKeys[existing.id] = handBrakeAPIKey
        }
    }

    public func syncBackupSSHEndpointToSettings() {
        if settings.offload.targetType == .ssh {
            settings.offload.destinationTarget = backupSSHEndpoint.composedTarget()
        }
        if settings.backupProfiles.isEmpty {
            settings.backupProfiles.append(BackupProfileConfig(
                id: BackupProfileConfig.legacyMigratedID,
                name: "Primary Backup",
                enabled: true,
                config: settings.offload,
                notifyOnCompletion: settings.notifyOnOffloadCompletion,
                notifyOnMissedCatchUp: settings.notifyOnMissedBackupCatchUp
            ))
        } else {
            settings.backupProfiles[0].config = settings.offload
            settings.backupProfiles[0].notifyOnCompletion = settings.notifyOnOffloadCompletion
            settings.backupProfiles[0].notifyOnMissedCatchUp = settings.notifyOnMissedBackupCatchUp
        }
    }

    public func syncAllEndpointPartsToSettings() {
        syncProxmoxEndpointToSettings()
        settings.syncLegacyMirrorFields()
    }

    // MARK: - Multi-Instance CRUD Helpers

    @discardableResult
    public func addARMInstance() -> ARMInstanceConfig {
        let index = settings.armInstances.count + 1
        let instance = ARMInstanceConfig(
            name: index == 1 ? "ARM Ripper" : "ARM Ripper \(index)",
            enabled: true,
            mode: .httpEndpoint,
            endpointURL: "",
            logPath: "",
            allowSelfSignedCerts: false,
            notifyOnCompletion: true
        )
        settings.armInstances.append(instance)
        settings.showRipperModule = true
        return instance
    }

    public func deleteARMInstance(id: UUID) {
        settings.armInstances.removeAll { $0.id == id }
        armSnapshots.removeValue(forKey: id)
        armErrors.removeValue(forKey: id)
        armAPIKeys.removeValue(forKey: id)
        instanceTestMessages.removeValue(forKey: id)
        instanceTestSucceeded.removeValue(forKey: id)
        try? settingsStore.deleteARMAPIKey(for: id)
    }

    @discardableResult
    public func addEngramInstance() -> EngramInstanceConfig {
        let index = settings.engramInstances.count + 1
        let instance = EngramInstanceConfig(
            name: index == 1 ? "Engram" : "Engram \(index)",
            enabled: true,
            mode: .httpEndpoint,
            endpointURL: "",
            dockerContainerName: "engram",
            notifyOnCompletion: true,
            notifyOnReviewNeeded: true
        )
        settings.engramInstances.append(instance)
        settings.showEngramModule = true
        return instance
    }

    public func deleteEngramInstance(id: UUID) {
        settings.engramInstances.removeAll { $0.id == id }
        engramSnapshots.removeValue(forKey: id)
        engramErrors.removeValue(forKey: id)
        engramAPIKeys.removeValue(forKey: id)
        instanceTestMessages.removeValue(forKey: id)
        instanceTestSucceeded.removeValue(forKey: id)
        try? settingsStore.deleteEngramAPIKey(for: id)
    }

    @discardableResult
    public func addHandBrakeInstance(duplicatingSSHHostFrom source: HandBrakeInstanceConfig? = nil) -> HandBrakeInstanceConfig {
        let index = settings.handBrakeInstances.count + 1
        let instance: HandBrakeInstanceConfig
        if let source {
            instance = HandBrakeInstanceConfig(
                name: "HandBrake \(index)",
                enabled: true,
                mode: .sshDocker,
                sshTarget: source.sshTarget,
                sshPort: source.sshPort,
                sshIdentityFile: source.sshIdentityFile,
                dockerContainerName: "handbrake-\(index)",
                remoteLogPath: "",
                webGUIURL: "",
                notifyOnCompletion: source.notifyOnCompletion
            )
        } else {
            instance = HandBrakeInstanceConfig(
                name: index == 1 ? "HandBrake" : "HandBrake \(index)",
                enabled: true,
                mode: .sshDocker,
                dockerContainerName: "handbrake",
                notifyOnCompletion: true
            )
        }
        settings.handBrakeInstances.append(instance)
        settings.showHandBrakeModule = true
        settings.syncLegacyMirrorFields()
        return instance
    }

    public func deleteHandBrakeInstance(id: UUID) {
        settings.handBrakeInstances.removeAll { $0.id == id }
        handBrakeSnapshots.removeValue(forKey: id)
        handBrakeErrors.removeValue(forKey: id)
        handBrakeAPIKeys.removeValue(forKey: id)
        instanceTestMessages.removeValue(forKey: id)
        instanceTestSucceeded.removeValue(forKey: id)
        try? settingsStore.deleteHandBrakeAPIKey(for: id)
        settings.syncLegacyMirrorFields()
    }

    @discardableResult
    public func addBackupProfile(duplicating source: BackupProfileConfig? = nil) -> BackupProfileConfig {
        let index = settings.backupProfiles.count + 1
        let profile: BackupProfileConfig
        if let source {
            var copiedConfig = source.config
            copiedConfig.schedule.lastScheduledRunAt = nil
            profile = BackupProfileConfig(
                name: "\(source.displayName) Copy",
                enabled: true,
                config: copiedConfig,
                notifyOnCompletion: source.notifyOnCompletion,
                notifyOnMissedCatchUp: source.notifyOnMissedCatchUp
            )
        } else {
            profile = BackupProfileConfig(
                name: index == 1 ? "Primary Backup" : "Backup Profile \(index)",
                enabled: true,
                config: OffloadConfig(),
                notifyOnCompletion: true,
                notifyOnMissedCatchUp: true
            )
        }
        settings.backupProfiles.append(profile)
        settings.showBackupModule = true
        return profile
    }

    public func deleteBackupProfile(id: UUID) {
        cancelOffload(profileID: id)
        settings.backupProfiles.removeAll { $0.id == id }
        backupStates.removeValue(forKey: id)
        activeBackupModes.removeValue(forKey: id)
        backupQuickActionErrors.removeValue(forKey: id)
        expandedRsyncLogProfileIDs.remove(id)
        offloadServices.removeValue(forKey: id)
        settings.syncLegacyMirrorFields()
    }

    public func backupProfile(for id: UUID) -> BackupProfileConfig? {
        settings.backupProfiles.first(where: { $0.id == id })
    }

    public func backupState(for profileID: UUID) -> OffloadRunState {
        backupStates[profileID] ?? .idle
    }

    public func activeBackupMode(for profileID: UUID) -> OffloadTransferMode {
        activeBackupModes[profileID] ?? .oneWayBackup
    }

    public func isProfileOffline(_ id: UUID, in errors: [UUID: String]) -> Bool {
        !settings.demoModeEnabled && errors[id] != nil
    }

    // MARK: - General Helpers

    public var isLoginItemAvailable: Bool {
        loginItemService.isAvailable
    }

    public var configFileURL: URL {
        settingsStore.configFileURL
    }

    public var configDisplayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = settingsStore.configFileURL.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    public func revealConfigInFinder() {
        if !FileManager.default.fileExists(atPath: settingsStore.configFileURL.path) {
            try? settingsStore.saveSettings(settings)
        }
        NSApp.activate(ignoringOtherApps: true)
        NSWorkspace.shared.activateFileViewerSelecting([settingsStore.configFileURL])
    }

    public func setStartAtLogin(_ enabled: Bool) {
        do {
            try loginItemService.setEnabled(enabled)
            startAtLogin = loginItemService.isEnabled
            loginItemFeedback = loginItemService.statusNote
        } catch {
            startAtLogin = loginItemService.isEnabled
            loginItemFeedback = error.localizedDescription
        }
    }

    public func savePopoverDimensions(width: Double, height: Double) {
        let clampedW = min(max(width, 380), 620)
        let clampedH = min(max(height, 360), 920)
        settings.popoverWidth = clampedW
        settings.popoverHeight = clampedH
        onPopoverSizeChange?(CGSize(width: clampedW, height: clampedH))
        try? settingsStore.saveSettings(settings)
    }

    public func resetPopoverDimensions() {
        settings.popoverWidth = 412.0
        settings.popoverHeight = 0.0
        try? settingsStore.saveSettings(settings)
        onRequestAutoFit?()
    }

    public func updateDesktopWidget(_ config: DesktopWidgetConfig) {
        settings.desktopWidget = config
        try? settingsStore.saveSettings(settings)
        onDesktopWidgetChanged?()
    }

    public func saveDesktopWidgetPosition(
        x: Double,
        y: Double,
        relativeX: Double? = nil,
        relativeY: Double? = nil,
        screenName: String? = nil
    ) {
        settings.desktopWidget.originX = x
        settings.desktopWidget.originY = y
        if let relativeX, let relativeY {
            settings.desktopWidget.relativeX = relativeX
            settings.desktopWidget.relativeY = relativeY
        }
        if let screenName {
            settings.desktopWidget.preferredScreenName = screenName
        }
        try? settingsStore.saveSettings(settings)
    }

    public var themePalette: RackTrayPalette {
        RackTrayPalette.resolve(from: settings)
    }

    public func applyLookAndFeel() {
        try? settingsStore.saveSettings(settings)
        onLookAndFeelChanged?()
        onDesktopWidgetChanged?()
    }

    public func completeOnboarding() {
        syncProxmoxEndpointToSettings()
        syncARMEndpointToSettings()
        syncHandBrakeHTTPEndpointToSettings()
        syncHandBrakeSSHEndpointToSettings()
        syncBackupSSHEndpointToSettings()
        settings.hasCompletedOnboarding = true
        if settings.isProxmoxConfigured || settings.isRipperConfigured || settings.isEngramConfigured || settings.isHandBrakeConfigured || settings.isAnyBackupConfigured {
            settings.demoModeEnabled = false
        }
        saveSettings()
        onLookAndFeelChanged?()
        onDesktopWidgetChanged?()
    }

    public func openSetupWizard() {
        onRequestOpenWizard?()
    }

    public func openSettings(section: SettingsSection? = nil) {
        settingsBannerMessage = nil
        onRequestOpenSettings?(section)
    }

    // MARK: - Quick Shortcuts (Browser, Finder, SMB Mount & Favicons)

    public func openURLInBrowser(_ url: URL) {
        onRequestClosePopover?()
        NSWorkspace.shared.open(url)
    }

    public func openShortcutURL(_ url: URL) {
        shortcutActionError = nil
        if url.scheme?.lowercased() == "smb" {
            onRequestClosePopover?()
            mountAndOpenSMBShare(url, onError: { [weak self] message in
                self?.shortcutActionError = message
            })
            return
        }
        onRequestClosePopover?()
        if !NSWorkspace.shared.open(url) {
            shortcutActionError = "Could not open \(url.absoluteString)"
        }
    }

    private func mountAndOpenSMBShare(_ smbURL: URL, onError: @escaping @MainActor (String) -> Void) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let localURL = try await self.smbMountService.mountAndResolveLocalURL(for: smbURL)
                _ = NSWorkspace.shared.open(localURL)
            } catch SMBMountError.cancelled {
                // User cancelled the macOS credentials dialog — do not surface as an error
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    public func openProxmoxWebGUI() {
        if let url = settings.proxmoxWebGUIURL {
            openURLInBrowser(url)
        }
    }

    public func openARMWebGUI(instance: ARMInstanceConfig? = nil) {
        if let url = instance?.resolvedWebGUIURL ?? settings.armWebGUIURL {
            openURLInBrowser(url)
        }
    }

    public func openEngramWebGUI(instance: EngramInstanceConfig) {
        if let url = instance.resolvedWebGUIURL {
            openURLInBrowser(url)
        }
    }

    public func openHandBrakeWebGUI(instance: HandBrakeInstanceConfig? = nil) {
        if let url = instance?.resolvedWebGUIURL ?? settings.handBrakeWebGUIURL {
            openURLInBrowser(url)
        }
    }

    public func openBackupSourceInFinder(profileID: UUID? = nil) {
        let pid = profileID ?? primaryBackupProfileID
        backupQuickActionErrors.removeValue(forKey: pid)
        guard let profile = backupProfile(for: pid) else { return }
        let raw = profile.config.sourcePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let expanded = NSString(string: raw).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        if FileManager.default.fileExists(atPath: url.path) {
            onRequestClosePopover?()
            NSWorkspace.shared.open(url)
        } else {
            backupQuickActionErrors[pid] = "Source folder not found: \(raw)"
        }
    }

    public func openBackupDestinationInFinder(profileID: UUID? = nil) {
        let pid = profileID ?? primaryBackupProfileID
        backupQuickActionErrors.removeValue(forKey: pid)
        guard let profile = backupProfile(for: pid) else { return }
        switch profile.config.targetType {
        case .smb:
            let raw = profile.config.destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return }
            let expanded = NSString(string: raw).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            if FileManager.default.fileExists(atPath: url.path) {
                onRequestClosePopover?()
                NSWorkspace.shared.open(url)
            } else {
                backupQuickActionErrors[pid] = "SMB share not mounted at \(raw)"
            }
        case .ssh:
            guard let smbURL = profile.config.resolvedSSHSMBURL else {
                backupQuickActionErrors[pid] = "Invalid SMB share URL: \(profile.config.sshSMBShareURL)"
                return
            }
            onRequestClosePopover?()
            mountAndOpenSMBShare(smbURL, onError: { [weak self] message in
                self?.backupQuickActionErrors[pid] = message
            })
        }
    }

    public func preloadShortcutFavicons() {
        for shortcut in settings.additionalShortcuts where !shortcut.isSMBShortcut && shortcut.iconKind == .favicon {
            loadFaviconIfNeeded(for: shortcut)
        }
    }

    public func loadFaviconIfNeeded(for shortcut: AdditionalShortcut, forceRefresh: Bool = false) {
        guard !shortcut.isSMBShortcut, shortcut.iconKind == .favicon, let url = shortcut.resolvedURL else { return }
        if !forceRefresh && (faviconImages[shortcut.id] != nil || loadingFaviconIDs.contains(shortcut.id)) {
            return
        }
        loadingFaviconIDs.insert(shortcut.id)
        let id = shortcut.id
        Task { [weak self] in
            guard let self else { return }
            let data = await self.faviconService.fetchFaviconData(for: url, forceRefresh: forceRefresh)
            self.loadingFaviconIDs.remove(id)
            if let data, let image = NSImage(data: data) {
                self.faviconImages[id] = image
            }
        }
    }

    public func customImage(for shortcut: AdditionalShortcut) -> NSImage? {
        let trimmed = shortcut.customImagePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let expanded = NSString(string: trimmed).expandingTildeInPath
        return NSImage(contentsOfFile: expanded)
    }

    public func addShortcut(_ shortcut: AdditionalShortcut) {
        guard settings.additionalShortcuts.count < AdditionalShortcut.maxCount else { return }
        settings.additionalShortcuts.append(shortcut)
        try? settingsStore.saveSettings(settings)
        loadFaviconIfNeeded(for: shortcut)
    }

    public func updateShortcut(_ shortcut: AdditionalShortcut) {
        guard let idx = settings.additionalShortcuts.firstIndex(where: { $0.id == shortcut.id }) else { return }
        settings.additionalShortcuts[idx] = shortcut
        faviconImages.removeValue(forKey: shortcut.id)
        try? settingsStore.saveSettings(settings)
        loadFaviconIfNeeded(for: shortcut, forceRefresh: true)
    }

    public func deleteShortcut(id: UUID) {
        settings.additionalShortcuts.removeAll { $0.id == id }
        faviconImages.removeValue(forKey: id)
        try? settingsStore.saveSettings(settings)
    }

    // MARK: - Multi-Node Proxmox & Opt-In Power Actions

    public func selectProxmoxNode(_ nodeName: String) {
        selectedProxmoxNode = nodeName
        settings.proxmoxNodeName = nodeName
        proxmoxActionMessage = nil
        try? settingsStore.saveSettings(settings)
        Task { await refreshProxmox() }
    }

    public func runLXCAction(_ action: LXCPowerAction, container: LXCContainer) async {
        guard settings.enableProxmoxLXCActions else { return }
        guard !busyContainerVMIDs.contains(container.vmid) else { return }

        if settings.demoModeEnabled {
            proxmoxActionIsError = false
            proxmoxActionMessage = "Demo: \(action.displayName) requested for \(container.displayName)"
            return
        }

        let nodeName = proxmoxSnapshot?.nodeName ?? settings.proxmoxNodeName
        guard !nodeName.isEmpty else { return }

        busyContainerVMIDs.insert(container.vmid)
        proxmoxActionMessage = nil
        defer { busyContainerVMIDs.remove(container.vmid) }

        let config = ProxmoxConnectionConfig(
            hostURL: settings.proxmoxHostURL,
            nodeName: nodeName,
            tokenID: settings.proxmoxTokenID,
            tokenSecret: proxmoxTokenSecret,
            allowSelfSignedCerts: settings.allowSelfSignedCerts
        )

        do {
            _ = try await proxmoxService.performLXCAction(action, vmid: container.vmid, nodeName: nodeName, config: config)
            proxmoxActionIsError = false
            proxmoxActionMessage = "\(action.displayName) sent to \(container.displayName)."
            try? await Task.sleep(for: .seconds(1.5))
            await refreshProxmox()
        } catch {
            proxmoxActionIsError = true
            proxmoxActionMessage = "\(container.displayName) \(action.displayName.lowercased()) failed: \(error.localizedDescription)"
        }
    }

    public func runNodeAction(_ action: NodePowerAction) async {
        guard settings.enableProxmoxNodeActions else { return }
        guard !isRunningNodePowerAction else { return }

        let nodeName = proxmoxSnapshot?.nodeName ?? settings.proxmoxNodeName
        guard !nodeName.isEmpty else { return }

        if settings.demoModeEnabled {
            proxmoxActionIsError = false
            proxmoxActionMessage = "Demo: \(action.displayName) requested for \(nodeName)"
            return
        }

        isRunningNodePowerAction = true
        proxmoxActionMessage = nil
        defer { isRunningNodePowerAction = false }

        let config = ProxmoxConnectionConfig(
            hostURL: settings.proxmoxHostURL,
            nodeName: nodeName,
            tokenID: settings.proxmoxTokenID,
            tokenSecret: proxmoxTokenSecret,
            allowSelfSignedCerts: settings.allowSelfSignedCerts
        )

        do {
            _ = try await proxmoxService.performNodeAction(action, nodeName: nodeName, config: config)
            proxmoxActionIsError = false
            proxmoxActionMessage = "\(action.displayName) command sent to \(nodeName)."
        } catch {
            proxmoxActionIsError = true
            proxmoxActionMessage = "\(action.displayName) failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Computed Offline & Menu Bar State

    public var isProxmoxOffline: Bool {
        !settings.demoModeEnabled && proxmoxError != nil
    }

    public var isRipperOffline: Bool {
        guard !settings.demoModeEnabled else { return false }
        let configured = settings.enabledARMInstances.filter(\.isConfigured)
        guard !configured.isEmpty else { return false }
        return configured.allSatisfy { armErrors[$0.id] != nil }
    }

    public var isEngramOffline: Bool {
        guard !settings.demoModeEnabled else { return false }
        let configured = settings.enabledEngramInstances.filter(\.isConfigured)
        guard !configured.isEmpty else { return false }
        return configured.allSatisfy { engramErrors[$0.id] != nil }
    }

    public var isHandBrakeOffline: Bool {
        guard !settings.demoModeEnabled else { return false }
        let configured = settings.enabledHandBrakeInstances.filter(\.isConfigured)
        guard !configured.isEmpty else { return false }
        return configured.allSatisfy { handBrakeErrors[$0.id] != nil }
    }

    private var resolvedMenuBarStatus: MenuBarStatusResolver.ResolvedStatus {
        let activeBackupStates = settings.enabledBackupProfiles.map { backupStates[$0.id] ?? .idle }
        let armStateList = settings.enabledARMInstances.map { inst in
            (snapshot: armSnapshots[inst.id], isOffline: !settings.demoModeEnabled && armErrors[inst.id] != nil)
        }
        let engramStateList = settings.enabledEngramInstances.map { inst in
            (snapshot: engramSnapshots[inst.id], isOffline: !settings.demoModeEnabled && engramErrors[inst.id] != nil)
        }
        let hbStateList = settings.enabledHandBrakeInstances.map { inst in
            (snapshot: handBrakeSnapshots[inst.id], isOffline: !settings.demoModeEnabled && handBrakeErrors[inst.id] != nil)
        }

        return MenuBarStatusResolver.resolveMultiInstance(
            defaultSymbolName: settings.menuBarIcon.symbolName,
            showBackupModule: settings.showBackupModule,
            backupStates: activeBackupStates,
            showRipperModule: settings.showRipperModule,
            ripperStates: armStateList,
            showEngramModule: settings.showEngramModule,
            engramStates: engramStateList,
            showHandBrakeModule: settings.showHandBrakeModule && settings.hasAnyEnabledHandBrake,
            handBrakeStates: hbStateList,
            showProxmoxModule: settings.showProxmoxModule,
            proxmoxSnapshot: proxmoxSnapshot,
            isProxmoxOffline: isProxmoxOffline
        )
    }

    public var menuBarSymbolName: String {
        resolvedMenuBarStatus.symbolName
    }

    public var menuBarBadgeText: String? {
        resolvedMenuBarStatus.badgeText
    }

    // MARK: - Lifecycle & Polling

    public var currentAppVersionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0"
    }

    public var currentAppVersion: AppVersion {
        AppVersion(parsing: currentAppVersionString) ?? AppVersion(major: 1, minor: 7, patch: 0)
    }

    public var isRunningFromAppBundle: Bool {
        NotificationService.isRunningInsideAppBundle
    }

    public var hasAvailableUpdate: Bool {
        updateState.availableRelease != nil
    }

    public func startMonitoring() {
        Task { [weak self] in
            guard let self else { return }
            await self.notificationService.setRouteHandler { [weak self] route in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if route == "updates" {
                        self.openSettings(section: .updates)
                    } else if route.hasPrefix("engram-web:") {
                        let idStr = String(route.dropFirst("engram-web:".count))
                        if let uuid = UUID(uuidString: idStr),
                           let inst = self.settings.engramInstances.first(where: { $0.id == uuid }) {
                            self.openEngramWebGUI(instance: inst)
                        }
                    }
                }
            }
            await self.notificationService.requestPermissionIfPossible()
        }

        // Ensure already-enabled profile schedules have an armed baseline timestamp
        var scheduleArmedChanged = false
        for idx in settings.backupProfiles.indices {
            if settings.backupProfiles[idx].config.schedule.isEnabled &&
                settings.backupProfiles[idx].config.schedule.scheduleEnabledAt == nil &&
                settings.backupProfiles[idx].config.schedule.lastScheduledRunAt == nil {
                settings.backupProfiles[idx].config.schedule.scheduleEnabledAt = Date()
                scheduleArmedChanged = true
            }
        }
        if scheduleArmedChanged {
            settings.syncLegacyMirrorFields()
            try? settingsStore.saveSettings(settings)
        }

        preloadShortcutFavicons()
        restartPollingLoop()
        startBackupSchedulerLoop()
        registerWakeObserver()

        if settings.checkForUpdatesOnStart {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self else { return }
                await self.checkForUpdates(userInitiated: false)
            }
        }
    }

    private func registerWakeObserver() {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                // Allow network / Tailscale / SMB shares a few seconds to reconnect after macOS wakes
                try? await Task.sleep(for: .seconds(5))
                self?.checkScheduledBackupsIfDue()
            }
        }
    }

    private func startBackupSchedulerLoop() {
        backupScheduleTask?.cancel()
        backupScheduleTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled {
                self.checkScheduledBackupsIfDue()
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { break }
                self.checkScheduledBackupsIfDue()
            }
        }
    }

    private func checkScheduledBackupsIfDue() {
        guard settings.showBackupModule else { return }
        let now = Date()
        var didUpdateTimestamp = false

        for idx in settings.backupProfiles.indices {
            let profile = settings.backupProfiles[idx]
            guard profile.isConfigured,
                  profile.config.schedule.isEnabled,
                  !backupState(for: profile.id).isRunning else {
                continue
            }

            guard let reason = profile.config.schedule.dueReason(now: now) else { continue }
            settings.backupProfiles[idx].config.schedule.lastScheduledRunAt = now
            didUpdateTimestamp = true

            if case .missedCatchUp(let missedSlot) = reason, profile.notifyOnMissedCatchUp {
                let slotText = Self.formatMissedSlotDate(missedSlot)
                let profileName = profile.displayName
                Task {
                    _ = await self.notificationService.sendNotification(
                        title: "RackTray — Catching Up on Missed Backup",
                        subtitle: profileName,
                        body: "Your scheduled backup from \(slotText) was missed. Starting transfer now."
                    )
                }
            }

            startOffload(profileID: profile.id, mode: .oneWayBackup)
        }

        if didUpdateTimestamp {
            settings.syncLegacyMirrorFields()
            try? settingsStore.saveSettings(settings)
        }
    }

    private static func formatMissedSlotDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    public func markBackupScheduleModified(profileID: UUID? = nil) {
        let pid = profileID ?? primaryBackupProfileID
        guard let idx = settings.backupProfiles.firstIndex(where: { $0.id == pid }) else { return }
        if settings.backupProfiles[idx].config.schedule.isEnabled {
            settings.backupProfiles[idx].config.schedule.scheduleEnabledAt = Date()
        } else {
            settings.backupProfiles[idx].config.schedule.scheduleEnabledAt = nil
        }
        settings.syncLegacyMirrorFields()
    }

    // MARK: - Automatic App Updates

    public func saveUpdatePreferences() {
        try? settingsStore.saveSettings(settings)
    }

    public func checkForUpdates(userInitiated: Bool = true) async {
        guard !updateState.isBusy else { return }

        updateState = .checking
        let installedVersion = currentAppVersion

        do {
            if let release = try await updateService.checkForUpdate(currentVersion: installedVersion) {
                lastUpdateCheckAt = Date()
                updateState = .updateAvailable(release)

                if settings.automaticallyInstallUpdates && isRunningFromAppBundle {
                    installUpdate(release)
                } else if !userInitiated && lastNotifiedUpdateVersion != release.version {
                    lastNotifiedUpdateVersion = release.version
                    _ = await notificationService.sendNotification(
                        title: "RackTray Update Available",
                        subtitle: "v\(installedVersion.description) → v\(release.version.description)",
                        body: "Click to open Updates in Settings and install \(release.title).",
                        actionRoute: "updates"
                    )
                }
            } else {
                let checked = Date()
                lastUpdateCheckAt = checked
                updateState = .upToDate(checkedAt: checked)
            }
        } catch {
            if userInitiated {
                updateState = .failed(message: error.localizedDescription, release: nil)
            } else {
                updateState = .idle
            }
        }
    }

    public func installUpdate(_ release: AppUpdateRelease) {
        guard !updateState.isBusy else { return }

        let targetBundleURL = Bundle.main.bundleURL
        updateState = .downloading(release: release, progress: 0.0, status: "Starting download…")

        updateTask?.cancel()
        updateTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.updateService.downloadAndInstall(
                    release: release,
                    targetAppBundleURL: targetBundleURL
                ) { [weak self] event in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        switch event {
                        case .downloading(let progress, let status):
                            self.updateState = .downloading(release: release, progress: progress, status: status)
                        case .installing(let status):
                            self.updateState = .installing(release: release, status: status)
                        }
                    }
                }

                try? await Task.sleep(for: .milliseconds(350))
                NSApplication.shared.terminate(nil)
            } catch {
                self.updateState = .failed(message: error.localizedDescription, release: release)
            }
        }
    }

    public func restartPollingLoop() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.refreshAll()
                let interval = max(self.settings.pollIntervalSeconds, 3.0)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    public func refreshAll() async {
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }

        async let pveTask: Void = refreshProxmox()
        async let ripTask: Void = refreshRipper()
        async let engramTask: Void = refreshEngram()
        async let hbTask: Void = refreshHandBrake()
        _ = await (pveTask, ripTask, engramTask, hbTask)
    }

    public func refreshProxmox() async {
        guard settings.showProxmoxModule else { return }
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }

        guard settings.isProxmoxConfigured else {
            proxmoxSnapshot = nil
            proxmoxError = nil
            return
        }

        isRefreshingProxmox = true
        defer { isRefreshingProxmox = false }

        let config = ProxmoxConnectionConfig(
            hostURL: settings.proxmoxHostURL,
            nodeName: settings.proxmoxNodeName,
            tokenID: settings.proxmoxTokenID,
            tokenSecret: proxmoxTokenSecret,
            allowSelfSignedCerts: settings.allowSelfSignedCerts
        )

        do {
            let snapshot = try await proxmoxService.fetchSnapshot(config: config)
            self.proxmoxSnapshot = snapshot
            self.proxmoxError = nil
        } catch {
            self.proxmoxError = error.localizedDescription
        }
    }

    public func refreshRipper() async {
        guard settings.showRipperModule else { return }
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }

        let instances = settings.enabledARMInstances.filter(\.isConfigured)
        let activeIDs = Set(instances.map(\.id))
        armSnapshots = armSnapshots.filter { activeIDs.contains($0.key) }
        armErrors = armErrors.filter { activeIDs.contains($0.key) }
        guard !instances.isEmpty else { return }

        let tasks = instances.map { instance in
            Task { @MainActor [weak self] in
                await self?.refreshARMInstance(instance)
            }
        }
        for task in tasks {
            await task.value
        }
    }

    public func refreshARMInstance(_ instance: ARMInstanceConfig) async {
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }
        guard instance.isConfigured else { return }

        refreshingARMIDs.insert(instance.id)
        defer { refreshingARMIDs.remove(instance.id) }

        let apiKey = armAPIKeys[instance.id] ?? (instance.id == ARMInstanceConfig.legacyMigratedID ? ripperAPIKey : "")

        do {
            let result = try await ripperService.poll(instance: instance, apiKey: apiKey)
            armSnapshots[instance.id] = result.snapshot
            armErrors.removeValue(forKey: instance.id)

            if instance.notifyOnCompletion {
                for event in result.newlyCompleted {
                    let prefix = settings.enabledARMInstances.count > 1 ? "\(instance.displayName) · " : ""
                    let subtitle = event.discType.map { "\(prefix)\($0) Rip Complete" } ?? "\(prefix)Disc Rip Complete"
                    _ = await notificationService.sendNotification(
                        title: "RackTray — Disc Ready",
                        subtitle: subtitle,
                        body: "\(event.title) finished ripping/encoding."
                    )
                }
            }
        } catch {
            armErrors[instance.id] = error.localizedDescription
        }
    }

    public func refreshEngram() async {
        guard settings.showEngramModule else { return }
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }

        let instances = settings.enabledEngramInstances.filter(\.isConfigured)
        let activeIDs = Set(instances.map(\.id))
        engramSnapshots = engramSnapshots.filter { activeIDs.contains($0.key) }
        engramErrors = engramErrors.filter { activeIDs.contains($0.key) }
        guard !instances.isEmpty else { return }

        let tasks = instances.map { instance in
            Task { @MainActor [weak self] in
                await self?.refreshEngramInstance(instance)
            }
        }
        for task in tasks {
            await task.value
        }
    }

    public func refreshEngramInstance(_ instance: EngramInstanceConfig) async {
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }
        guard instance.isConfigured else { return }

        refreshingEngramIDs.insert(instance.id)
        defer { refreshingEngramIDs.remove(instance.id) }

        let apiKey = engramAPIKeys[instance.id] ?? ""

        do {
            let result = try await engramService.poll(instance: instance, apiKey: apiKey)
            engramSnapshots[instance.id] = result.snapshot
            engramErrors.removeValue(forKey: instance.id)

            if instance.notifyOnCompletion {
                for event in result.newlyCompleted {
                    _ = await notificationService.sendNotification(
                        title: "RackTray — Engram Complete",
                        subtitle: instance.displayName,
                        body: "\(event.title) finished ripping and organizing."
                    )
                }
            }

            if instance.notifyOnReviewNeeded {
                for review in result.newlyNeedsReview {
                    let detail = review.reason ?? "Human review required in Engram's Web GUI."
                    _ = await notificationService.sendNotification(
                        title: "RackTray — Engram Review Needed",
                        subtitle: "\(instance.displayName) · \(review.title)",
                        body: detail,
                        actionRoute: "engram-web:\(instance.id.uuidString)"
                    )
                }
            }
        } catch {
            engramErrors[instance.id] = error.localizedDescription
        }
    }

    public func refreshHandBrake() async {
        guard settings.showHandBrakeModule else { return }
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }

        let instances = settings.enabledHandBrakeInstances.filter(\.isConfigured)
        let activeIDs = Set(instances.map(\.id))
        handBrakeSnapshots = handBrakeSnapshots.filter { activeIDs.contains($0.key) }
        handBrakeErrors = handBrakeErrors.filter { activeIDs.contains($0.key) }
        guard !instances.isEmpty else { return }

        let tasks = instances.map { instance in
            Task { @MainActor [weak self] in
                await self?.refreshHandBrakeInstance(instance)
            }
        }
        for task in tasks {
            await task.value
        }
    }

    public func refreshHandBrakeInstance(_ instance: HandBrakeInstanceConfig) async {
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }
        guard instance.isConfigured else { return }

        refreshingHandBrakeIDs.insert(instance.id)
        defer { refreshingHandBrakeIDs.remove(instance.id) }

        let apiKey = handBrakeAPIKeys[instance.id] ?? (instance.id == HandBrakeInstanceConfig.legacyMigratedID ? handBrakeAPIKey : "")

        do {
            let result = try await handBrakeService.poll(instance: instance, apiKey: apiKey)
            handBrakeSnapshots[instance.id] = result.snapshot
            handBrakeErrors.removeValue(forKey: instance.id)

            if instance.notifyOnCompletion {
                for event in result.newlyCompleted {
                    _ = await notificationService.sendNotification(
                        title: "RackTray — Encode Complete",
                        subtitle: "HandBrake · \(instance.displayName)",
                        body: "\(event.title) finished transcoding."
                    )
                }
            }
        } catch {
            handBrakeErrors[instance.id] = error.localizedDescription
        }
    }

    // MARK: - Settings Persistence & Connection Tests

    public func saveSettings() {
        syncAllEndpointPartsToSettings()
        do {
            try settingsStore.saveSettings(settings)
            try settingsStore.saveProxmoxTokenSecret(proxmoxTokenSecret)

            for inst in settings.armInstances {
                let key = armAPIKeys[inst.id] ?? ""
                try settingsStore.saveARMAPIKey(key, for: inst.id)
                if inst.id == ARMInstanceConfig.legacyMigratedID {
                    ripperAPIKey = key
                    try settingsStore.saveRipperAPIKey(key)
                }
            }
            for inst in settings.engramInstances {
                try settingsStore.saveEngramAPIKey(engramAPIKeys[inst.id] ?? "", for: inst.id)
            }
            for inst in settings.handBrakeInstances {
                let key = handBrakeAPIKeys[inst.id] ?? ""
                try settingsStore.saveHandBrakeAPIKey(key, for: inst.id)
                if inst.id == HandBrakeInstanceConfig.legacyMigratedID {
                    handBrakeAPIKey = key
                    try settingsStore.saveHandBrakeAPIKey(key)
                }
            }

            settingsBannerIsError = false
            settingsBannerMessage = "Settings saved to config.json & Keychain."
            Task {
                await ripperService.resetTracking()
                await engramService.resetTracking()
                await handBrakeService.resetTracking()
                restartPollingLoop()
            }
        } catch {
            settingsBannerIsError = true
            settingsBannerMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    public func testARMConnection() async {
        syncARMEndpointToSettings()
        isTestingARM = true
        armTestResultMessage = nil
        defer { isTestingARM = false }

        guard let first = settings.armInstances.first else {
            armTestSucceeded = false
            armTestResultMessage = "No ARM instance configured."
            return
        }

        do {
            let summary = try await ripperService.testConnection(
                instance: first,
                apiKey: armAPIKeys[first.id] ?? ripperAPIKey
            )
            armTestSucceeded = true
            armTestResultMessage = summary
        } catch {
            armTestSucceeded = false
            armTestResultMessage = error.localizedDescription
        }
    }

    public func testARMInstance(_ instance: ARMInstanceConfig) async {
        testingInstanceIDs.insert(instance.id)
        instanceTestMessages.removeValue(forKey: instance.id)
        defer { testingInstanceIDs.remove(instance.id) }

        do {
            let summary = try await ripperService.testConnection(
                instance: instance,
                apiKey: armAPIKeys[instance.id] ?? ""
            )
            instanceTestSucceeded[instance.id] = true
            instanceTestMessages[instance.id] = summary
        } catch {
            instanceTestSucceeded[instance.id] = false
            instanceTestMessages[instance.id] = error.localizedDescription
        }
    }

    public func testEngramInstance(_ instance: EngramInstanceConfig) async {
        testingInstanceIDs.insert(instance.id)
        instanceTestMessages.removeValue(forKey: instance.id)
        defer { testingInstanceIDs.remove(instance.id) }

        do {
            let summary = try await engramService.testConnection(
                instance: instance,
                apiKey: engramAPIKeys[instance.id] ?? ""
            )
            instanceTestSucceeded[instance.id] = true
            instanceTestMessages[instance.id] = summary
        } catch {
            instanceTestSucceeded[instance.id] = false
            instanceTestMessages[instance.id] = error.localizedDescription
        }
    }

    public func testHandBrakeConnection() async {
        syncHandBrakeHTTPEndpointToSettings()
        syncHandBrakeSSHEndpointToSettings()
        isTestingHandBrake = true
        handBrakeTestResultMessage = nil
        defer { isTestingHandBrake = false }

        do {
            let summary = try await handBrakeService.testConnection(
                config: settings.handBrake,
                apiKey: handBrakeAPIKey
            )
            handBrakeTestSucceeded = true
            handBrakeTestResultMessage = summary
        } catch {
            handBrakeTestSucceeded = false
            handBrakeTestResultMessage = error.localizedDescription
        }
    }

    public func testHandBrakeInstance(_ instance: HandBrakeInstanceConfig) async {
        testingInstanceIDs.insert(instance.id)
        instanceTestMessages.removeValue(forKey: instance.id)
        defer { testingInstanceIDs.remove(instance.id) }

        do {
            let summary = try await handBrakeService.testConnection(
                instance: instance,
                apiKey: handBrakeAPIKeys[instance.id] ?? ""
            )
            instanceTestSucceeded[instance.id] = true
            instanceTestMessages[instance.id] = summary
        } catch {
            instanceTestSucceeded[instance.id] = false
            instanceTestMessages[instance.id] = error.localizedDescription
        }
    }

    public func testProxmoxConnection() async {
        syncProxmoxEndpointToSettings()
        isTestingProxmox = true
        proxmoxTestResultMessage = nil
        defer { isTestingProxmox = false }

        let config = ProxmoxConnectionConfig(
            hostURL: settings.proxmoxHostURL,
            nodeName: settings.proxmoxNodeName,
            tokenID: settings.proxmoxTokenID,
            tokenSecret: proxmoxTokenSecret,
            allowSelfSignedCerts: settings.allowSelfSignedCerts
        )

        do {
            let result = try await proxmoxService.testConnection(config: config)
            proxmoxTestSucceeded = true
            proxmoxTestResultMessage = "Connected to \(result.nodeName) (\(result.latencyMs) ms) · \(result.containerCount) LXCs · \(result.zfsPoolCount) ZFS pool(s)"
        } catch {
            proxmoxTestSucceeded = false
            proxmoxTestResultMessage = error.localizedDescription
        }
    }

    public func sendTestNotification() async {
        let result = await notificationService.sendNotification(
            title: "RackTray HUD",
            subtitle: "Notification Test",
            body: "Disc ripper, Engram & folder backup alerts are active."
        )
        notificationTestFeedback = result.detail
    }

    // MARK: - One-Way Offload (`rsync -avh --progress`, NO `--delete`)

    public var rsyncCommandPreview: String {
        rsyncCommandPreview(for: primaryBackupProfileID)
    }

    public func rsyncCommandPreview(for profileID: UUID) -> String {
        guard let profile = backupProfile(for: profileID) else {
            return "rsync -avh --progress <source>/ <destination>"
        }
        do {
            let invocation = try RsyncCommandBuilder.build(config: profile.config, validateFilesystem: false)
            return invocation.humanReadableCommand
        } catch {
            return "rsync -avh --progress <source>/ <destination>"
        }
    }

    public func startOffload(profileID: UUID? = nil, mode: OffloadTransferMode = .oneWayBackup) {
        let pid = profileID ?? primaryBackupProfileID
        guard !backupState(for: pid).isRunning else { return }
        guard let profile = backupProfile(for: pid) else { return }

        let service: RsyncOffloadService
        if let existing = offloadServices[pid] {
            service = existing
        } else {
            let created = RsyncOffloadService()
            offloadServices[pid] = created
            service = created
        }

        let config = profile.config
        let notify = profile.notifyOnCompletion
        let profileName = profile.displayName
        activeBackupModes[pid] = mode
        backupStates[pid] = .running(RsyncProgress())

        offloadTasks[pid]?.cancel()
        offloadTasks[pid] = Task { [weak self] in
            guard let self else { return }
            await service.runOffload(config: config, mode: mode) { [weak self] event in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch event {
                    case .progress(let progress):
                        self.backupStates[pid] = .running(progress)
                    case .completed(let summary, let filesCount, let skippedItems):
                        self.backupStates[pid] = .succeeded(
                            summary: summary,
                            completedAt: Date(),
                            filesCount: filesCount,
                            skippedItems: skippedItems
                        )
                        if notify {
                            let isCleanup = (mode == .serverCleanup)
                            let title: String
                            if isCleanup {
                                title = skippedItems.isEmpty
                                    ? "RackTray — Server Cleanup Complete"
                                    : "RackTray — Server Cleanup Complete (\(skippedItems.count) skipped)"
                            } else {
                                title = skippedItems.isEmpty
                                    ? "RackTray — Backup Complete"
                                    : "RackTray — Backup Complete (\(skippedItems.count) skipped)"
                            }
                            let subtitle = isCleanup ? "\(profileName) · Server Cleanup" : profileName
                            Task {
                                _ = await self.notificationService.sendNotification(
                                    title: title,
                                    subtitle: subtitle,
                                    body: summary
                                )
                            }
                        }
                    case .cancelled:
                        self.backupStates[pid] = .cancelled(at: Date())
                    case .failed(let message, let troubleItems, let errorLog):
                        self.backupStates[pid] = .failed(
                            message: message,
                            at: Date(),
                            troubleItems: troubleItems,
                            errorLog: errorLog
                        )
                    }
                }
            }
        }
    }

    public func startServerCleanupSync(profileID: UUID? = nil) {
        startOffload(profileID: profileID, mode: .serverCleanup)
    }

    public func cancelOffload(profileID: UUID? = nil) {
        let pid = profileID ?? primaryBackupProfileID
        guard let service = offloadServices[pid] else { return }
        Task {
            await service.cancel()
        }
    }

    public func isBackupPatternExcluded(_ pattern: String, profileID: UUID? = nil) -> Bool {
        let pid = profileID ?? primaryBackupProfileID
        guard let profile = backupProfile(for: pid) else { return false }
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return profile.config.excludePatterns.contains(where: { existing in
            let normExisting = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            return normExisting == trimmed || normExisting == trimmed + "/" || normExisting + "/" == trimmed
        })
    }

    public func addBackupExcludePatterns(_ patterns: [String], profileID: UUID? = nil, retryAfter: Bool = false) {
        let pid = profileID ?? primaryBackupProfileID
        guard let idx = settings.backupProfiles.firstIndex(where: { $0.id == pid }) else { return }
        var changed = false
        for raw in patterns {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !isBackupPatternExcluded(trimmed, profileID: pid) else { continue }
            settings.backupProfiles[idx].config.excludePatterns.append(trimmed)
            changed = true
        }
        if changed {
            settings.syncLegacyMirrorFields()
            try? settingsStore.saveSettings(settings)
        }
        if retryAfter {
            startOffload(profileID: pid)
        }
    }

    public func removeBackupExcludePattern(_ pattern: String, profileID: UUID? = nil) {
        let pid = profileID ?? primaryBackupProfileID
        guard let idx = settings.backupProfiles.firstIndex(where: { $0.id == pid }) else { return }
        settings.backupProfiles[idx].config.excludePatterns.removeAll { $0 == pattern }
        settings.syncLegacyMirrorFields()
        try? settingsStore.saveSettings(settings)
    }

    public func addMacOSHomeDefaultExcludes(profileID: UUID? = nil) {
        addBackupExcludePatterns(OffloadConfig.macOSHomeDefaultExcludes, profileID: profileID, retryAfter: false)
    }

    // MARK: - Demo Mode

    private func applyDemoData() {
        proxmoxError = nil
        armErrors.removeAll()
        engramErrors.removeAll()
        handBrakeErrors.removeAll()

        let demoNodes = [
            ProxmoxNodeSummary(node: "pve-01", status: "online", cpu: 0.314, maxcpu: 16, mem: 42_949_672_960, maxmem: 68_719_476_736, uptime: 1_942_800),
            ProxmoxNodeSummary(node: "pve-02", status: "online", cpu: 0.142, maxcpu: 8, mem: 12_884_901_888, maxmem: 34_359_738_368, uptime: 812_400)
        ]

        let activeDemoNode = (selectedProxmoxNode == "pve-02" || settings.proxmoxNodeName == "pve-02") ? "pve-02" : "pve-01"

        if activeDemoNode == "pve-02" {
            proxmoxSnapshot = ProxmoxSnapshot(
                nodeName: "pve-02",
                availableNodes: demoNodes,
                cpuPercent: 14.2,
                cpuCores: 8,
                cpuModel: "Intel Core i5-12400T",
                memoryUsedBytes: 12_884_901_888,
                memoryTotalBytes: 34_359_738_368,
                uptimeSeconds: 812_400,
                loadAverage: ["0.38", "0.42", "0.35"],
                pveVersion: "pve-manager/8.3.2",
                containers: [
                    LXCContainer(vmid: 201, name: "nginx-edge", status: "running", cpu: 0.02, cpus: 2, mem: 260_000_000, maxmem: 1_073_741_824, uptime: 810_000),
                    LXCContainer(vmid: 202, name: "adguard", status: "running", cpu: 0.01, cpus: 1, mem: 180_000_000, maxmem: 536_870_912, uptime: 810_000),
                    LXCContainer(vmid: 203, name: "uptime-kuma", status: "running", cpu: 0.01, cpus: 1, mem: 210_000_000, maxmem: 1_073_741_824, uptime: 420_000)
                ],
                zfsPools: [
                    ZFSPoolStatus(
                        name: "nvme-pool",
                        health: .online,
                        sizeBytes: 2_000_000_000_000,
                        allocBytes: 640_000_000_000,
                        freeBytes: 1_360_000_000_000,
                        fragmentationPercent: 5,
                        scanSummary: "scrub repaired 0B in 00:08:14 with 0 errors"
                    )
                ],
                fetchedAt: Date()
            )
        } else {
            proxmoxSnapshot = ProxmoxSnapshot(
                nodeName: "pve-01",
                availableNodes: demoNodes,
                cpuPercent: 31.4,
                cpuCores: 16,
                cpuModel: "AMD Ryzen 7 PRO 5750G",
                memoryUsedBytes: 42_949_672_960,
                memoryTotalBytes: 68_719_476_736,
                uptimeSeconds: 1_942_800,
                loadAverage: ["1.42", "1.18", "0.95"],
                pveVersion: "pve-manager/8.3.2",
                containers: [
                    LXCContainer(vmid: 101, name: "jellyfin", status: "running", cpu: 0.14, cpus: 4, mem: 3_400_000_000, maxmem: 8_589_934_592, uptime: 1_940_000),
                    LXCContainer(vmid: 102, name: "nginx-proxy", status: "running", cpu: 0.02, cpus: 2, mem: 310_000_000, maxmem: 1_073_741_824, uptime: 1_940_000),
                    LXCContainer(vmid: 103, name: "portainer", status: "running", cpu: 0.03, cpus: 2, mem: 640_000_000, maxmem: 2_147_483_648, uptime: 1_210_000),
                    LXCContainer(vmid: 104, name: "pihole", status: "running", cpu: 0.01, cpus: 1, mem: 220_000_000, maxmem: 536_870_912, uptime: 1_940_000),
                    LXCContainer(vmid: 105, name: "staging-db", status: "stopped", cpu: 0.0, cpus: 2, mem: 0, maxmem: 4_294_967_296, uptime: 0)
                ],
                zfsPools: [
                    ZFSPoolStatus(
                        name: "rpool",
                        health: .online,
                        sizeBytes: 1_000_000_000_000,
                        allocBytes: 280_000_000_000,
                        freeBytes: 720_000_000_000,
                        fragmentationPercent: 8,
                        scanSummary: "scrub repaired 0B in 00:18:42 with 0 errors"
                    ),
                    ZFSPoolStatus(
                        name: "tank",
                        health: .degraded,
                        sizeBytes: 32_000_000_000_000,
                        allocBytes: 19_800_000_000_000,
                        freeBytes: 12_200_000_000_000,
                        fragmentationPercent: 14,
                        scanSummary: "resilver in progress since Fri Dec 4 01:12:04 — 64.2% done, 01:42:10 to go",
                        isResilvering: true,
                        resilverProgressPercent: 64.2,
                        readErrors: 0,
                        writeErrors: 0,
                        checksumErrors: 2
                    )
                ],
                fetchedAt: Date()
            )
        }

        // Demo ARM instances
        let armList = settings.enabledARMInstances.isEmpty
            ? [ARMInstanceConfig(id: ARMInstanceConfig.legacyMigratedID, name: "ARM Ripper")]
            : settings.enabledARMInstances
        for (idx, inst) in armList.enumerated() {
            if idx == 0 {
                armSnapshots[inst.id] = RipperSnapshot(
                    jobs: [
                        RipJob(
                            id: "demo-arm-\(idx)",
                            title: "Dune: Part Two (2024)",
                            discType: "BLU-RAY",
                            stage: .ripping,
                            progressPercent: 42.0,
                            eta: "00h09m15s",
                            detailLine: "MakeMKV · Optical Drive",
                            updatedAt: Date()
                        )
                    ],
                    sourceDescription: "arm-pi.local",
                    checkedAt: Date()
                )
            } else {
                armSnapshots[inst.id] = RipperSnapshot(jobs: [], sourceDescription: "arm-pi-\(idx + 1).local", checkedAt: Date())
            }
        }

        // Demo Engram instances
        let engramList = settings.enabledEngramInstances
        for (idx, inst) in engramList.enumerated() {
            if idx == 0 {
                engramSnapshots[inst.id] = EngramSnapshot(
                    jobs: [
                        EngramJob(
                            id: "demo-engram-1",
                            title: "The Office (S01)",
                            contentType: .tv,
                            stage: .ripping,
                            progressPercent: 48.2,
                            speed: "2.4x",
                            etaSeconds: 680,
                            currentTitle: 2,
                            totalTitles: 6,
                            currentEpisode: "S01E03",
                            remainingEpisodesCount: 4,
                            driveID: "/dev/sr0",
                            detailLine: "/dev/sr0 · Title 2/6",
                            updatedAt: Date()
                        )
                    ],
                    sourceDescription: "engram.local",
                    checkedAt: Date()
                )
            } else {
                engramSnapshots[inst.id] = EngramSnapshot(
                    jobs: [
                        EngramJob(
                            id: "demo-engram-2",
                            title: "Band of Brothers (S01)",
                            contentType: .tv,
                            stage: .reviewNeeded,
                            progressPercent: nil,
                            currentTitle: 2,
                            totalTitles: 2,
                            currentEpisode: "S01E02",
                            remainingEpisodesCount: 2,
                            reviewReason: "Low-confidence episode match (2 tracks)",
                            driveID: "/dev/sr1",
                            updatedAt: Date()
                        )
                    ],
                    sourceDescription: "nas-engram.local",
                    checkedAt: Date()
                )
            }
        }

        // Demo HandBrake instances
        let hbList = settings.enabledHandBrakeInstances
        for (idx, inst) in hbList.enumerated() {
            if idx == 0 {
                handBrakeSnapshots[inst.id] = RipperSnapshot(
                    jobs: [
                        RipJob(
                            id: "demo-hb-\(idx)",
                            title: "Interstellar (2014)",
                            discType: "BLU-RAY",
                            stage: .transcoding,
                            progressPercent: 78.5,
                            fps: 128.4,
                            eta: "00h06m40s",
                            detailLine: "jlesage/handbrake · H.265 10-bit · Task 1 of 1",
                            updatedAt: Date()
                        )
                    ],
                    sourceDescription: "pve-homelab/\(inst.dockerContainerName)",
                    checkedAt: Date()
                )
            } else {
                handBrakeSnapshots[inst.id] = RipperSnapshot(
                    jobs: [],
                    sourceDescription: "pve-homelab/\(inst.dockerContainerName)",
                    checkedAt: Date()
                )
            }
        }
    }
}
