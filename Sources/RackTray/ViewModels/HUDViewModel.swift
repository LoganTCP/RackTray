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

    // MARK: - Settings & Secrets

    public var settings: AppSettings
    public var proxmoxEndpoint: EndpointURLParts {
        didSet { syncProxmoxEndpointToSettings() }
    }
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

    public var ripperSnapshot: RipperSnapshot?
    public var ripperError: String?
    public var isRefreshingRipper: Bool = false

    public var handBrakeSnapshot: RipperSnapshot?
    public var handBrakeError: String?
    public var isRefreshingHandBrake: Bool = false

    public var offloadState: OffloadRunState = .idle
    public var activeOffloadMode: OffloadTransferMode = .oneWayBackup
    public var backupQuickActionError: String?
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

    // MARK: - Services

    private let settingsStore: SettingsStore
    private let proxmoxService = ProxmoxService()
    private let ripperService = RipperMonitorService()
    private let handBrakeService = HandBrakeMonitorService()
    private let offloadService = RsyncOffloadService()
    private let notificationService = NotificationService()
    private let loginItemService = LoginItemService()
    private let faviconService = FaviconService()
    private let smbMountService = SMBMountService()
    private let updateService = AppUpdateService()

    private var pollingTask: Task<Void, Never>?
    private var offloadTask: Task<Void, Never>?
    private var backupScheduleTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    public init(settingsStore: SettingsStore = SettingsStore()) {
        self.settingsStore = settingsStore
        let loaded = settingsStore.loadSettings()
        self.settings = loaded
        self.proxmoxEndpoint = EndpointURLParts.parse(
            loaded.proxmoxHostURL,
            defaultScheme: .https,
            defaultPort: "8006",
            defaultPath: ""
        )
        self.armEndpoint = EndpointURLParts.parse(
            loaded.ripperEndpointURL,
            defaultScheme: .http,
            defaultPort: "8080",
            defaultPath: "/json?mode=joblist"
        )
        self.handBrakeHTTPEndpoint = EndpointURLParts.parse(
            loaded.handBrake.endpointURL,
            defaultScheme: .http,
            defaultPort: "5800",
            defaultPath: "/status"
        )
        self.handBrakeSSHEndpoint = SSHTargetParts.parse(
            loaded.handBrake.sshTarget,
            defaultUser: "root"
        )
        self.backupSSHEndpoint = SSHBackupTargetParts.parse(
            loaded.offload.targetType == .ssh ? loaded.offload.destinationTarget : "",
            defaultUser: "root",
            defaultRemotePath: "/mnt/backups/"
        )
        self.proxmoxTokenSecret = (try? settingsStore.loadProxmoxTokenSecret()) ?? ""
        self.ripperAPIKey = (try? settingsStore.loadRipperAPIKey()) ?? ""
        self.handBrakeAPIKey = (try? settingsStore.loadHandBrakeAPIKey()) ?? ""
        self.startAtLogin = loginItemService.isEnabled
        self.loginItemFeedback = loginItemService.statusNote
    }

    public func syncProxmoxEndpointToSettings() {
        settings.proxmoxHostURL = proxmoxEndpoint.composedURLString(includePath: false)
    }

    public func syncARMEndpointToSettings() {
        settings.ripperEndpointURL = armEndpoint.composedURLString(includePath: true)
    }

    public func syncHandBrakeHTTPEndpointToSettings() {
        settings.handBrake.endpointURL = handBrakeHTTPEndpoint.composedURLString(includePath: true)
    }

    public func syncHandBrakeSSHEndpointToSettings() {
        settings.handBrake.sshTarget = handBrakeSSHEndpoint.composedTarget()
    }

    public func syncBackupSSHEndpointToSettings() {
        if settings.offload.targetType == .ssh {
            settings.offload.destinationTarget = backupSSHEndpoint.composedTarget()
        }
    }

    public func syncAllEndpointPartsToSettings() {
        syncProxmoxEndpointToSettings()
        syncARMEndpointToSettings()
        syncHandBrakeHTTPEndpointToSettings()
        syncHandBrakeSSHEndpointToSettings()
        syncBackupSSHEndpointToSettings()
    }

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
        // Ensure config.json exists before revealing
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
        let clampedH = min(max(height, 380), 920)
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

    public func saveDesktopWidgetPosition(x: Double, y: Double) {
        settings.desktopWidget.originX = x
        settings.desktopWidget.originY = y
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
        syncAllEndpointPartsToSettings()
        settings.hasCompletedOnboarding = true
        // Disable Demo Mode automatically when finishing setup with any configured real module
        if settings.isProxmoxConfigured || settings.isRipperConfigured || settings.isHandBrakeConfigured || settings.offload.isConfigured {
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

    public func openARMWebGUI() {
        if let url = settings.armWebGUIURL {
            openURLInBrowser(url)
        }
    }

    public func openHandBrakeWebGUI() {
        if let url = settings.handBrakeWebGUIURL {
            openURLInBrowser(url)
        }
    }

    public func openBackupSourceInFinder() {
        backupQuickActionError = nil
        let raw = settings.offload.sourcePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let expanded = NSString(string: raw).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        if FileManager.default.fileExists(atPath: url.path) {
            onRequestClosePopover?()
            NSWorkspace.shared.open(url)
        } else {
            backupQuickActionError = "Source folder not found: \(raw)"
        }
    }

    public func openBackupDestinationInFinder() {
        backupQuickActionError = nil
        switch settings.offload.targetType {
        case .smb:
            let raw = settings.offload.destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return }
            let expanded = NSString(string: raw).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            if FileManager.default.fileExists(atPath: url.path) {
                onRequestClosePopover?()
                NSWorkspace.shared.open(url)
            } else {
                backupQuickActionError = "SMB share not mounted at \(raw)"
            }
        case .ssh:
            guard let smbURL = settings.offload.resolvedSSHSMBURL else {
                backupQuickActionError = "Invalid SMB share URL: \(settings.offload.sshSMBShareURL)"
                return
            }
            onRequestClosePopover?()
            mountAndOpenSMBShare(smbURL, onError: { [weak self] message in
                self?.backupQuickActionError = message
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
        !settings.demoModeEnabled && ripperError != nil
    }

    public var isHandBrakeOffline: Bool {
        !settings.demoModeEnabled && handBrakeError != nil
    }

    private var resolvedMenuBarStatus: MenuBarStatusResolver.ResolvedStatus {
        MenuBarStatusResolver.resolve(
            defaultSymbolName: settings.menuBarIcon.symbolName,
            showBackupModule: settings.showBackupModule,
            offloadState: offloadState,
            showRipperModule: settings.showRipperModule,
            ripperSnapshot: ripperSnapshot,
            isRipperOffline: isRipperOffline,
            showHandBrakeModule: settings.showHandBrakeModule,
            handBrakeEnabled: settings.handBrake.enabled,
            handBrakeSnapshot: handBrakeSnapshot,
            isHandBrakeOffline: isHandBrakeOffline,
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
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.6.0"
    }

    public var currentAppVersion: AppVersion {
        AppVersion(parsing: currentAppVersionString) ?? AppVersion(major: 1, minor: 6, patch: 0)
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
                    }
                }
            }
            await self.notificationService.requestPermissionIfPossible()
        }

        // Ensure an already-enabled schedule has an armed baseline timestamp
        if settings.offload.schedule.isEnabled &&
            settings.offload.schedule.scheduleEnabledAt == nil &&
            settings.offload.schedule.lastScheduledRunAt == nil {
            settings.offload.schedule.scheduleEnabledAt = Date()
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
                self?.checkScheduledBackupIfDue()
            }
        }
    }

    private func startBackupSchedulerLoop() {
        backupScheduleTask?.cancel()
        backupScheduleTask = Task { [weak self] in
            guard let self else { return }
            // Check shortly after launch so missed scheduled backups catch up promptly
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled {
                self.checkScheduledBackupIfDue()
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { break }
                self.checkScheduledBackupIfDue()
            }
        }
    }

    private func checkScheduledBackupIfDue() {
        guard settings.showBackupModule,
              settings.offload.isConfigured,
              settings.offload.schedule.isEnabled,
              !offloadState.isRunning else {
            return
        }
        let now = Date()
        guard let reason = settings.offload.schedule.dueReason(now: now) else { return }
        settings.offload.schedule.lastScheduledRunAt = now
        try? settingsStore.saveSettings(settings)

        if case .missedCatchUp(let missedSlot) = reason, settings.notifyOnMissedBackupCatchUp {
            let slotText = Self.formatMissedSlotDate(missedSlot)
            Task {
                _ = await self.notificationService.sendNotification(
                    title: "RackTray — Catching Up on Missed Backup",
                    subtitle: "Scheduled Folder Backup",
                    body: "Your scheduled backup from \(slotText) was missed. Starting transfer now."
                )
            }
        }

        startOffload(mode: .oneWayBackup)
    }

    private static func formatMissedSlotDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    public func markBackupScheduleModified() {
        if settings.offload.schedule.isEnabled {
            settings.offload.schedule.scheduleEnabledAt = Date()
        } else {
            settings.offload.schedule.scheduleEnabledAt = nil
        }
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
                // Keep silent background startup checks unobtrusive when offline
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

                // Allow UI to display relaunching state briefly before exiting so the updater script swaps bundles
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
        async let hbTask: Void = refreshHandBrake()
        _ = await (pveTask, ripTask, hbTask)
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

        guard settings.isRipperConfigured else {
            ripperSnapshot = nil
            ripperError = nil
            return
        }

        isRefreshingRipper = true
        defer { isRefreshingRipper = false }

        do {
            let result = try await ripperService.poll(
                mode: settings.ripperMode,
                endpointURL: settings.ripperEndpointURL,
                apiKey: ripperAPIKey,
                allowSelfSignedCerts: settings.ripperAllowSelfSignedCerts,
                logPath: settings.ripperLogPath
            )
            self.ripperSnapshot = result.snapshot
            self.ripperError = nil

            if settings.notifyOnRipCompletion {
                for event in result.newlyCompleted {
                    let subtitle = event.discType.map { "\($0) Rip Complete" } ?? "Disc Rip Complete"
                    _ = await notificationService.sendNotification(
                        title: "RackTray — Disc Ready",
                        subtitle: subtitle,
                        body: "\(event.title) finished ripping/encoding."
                    )
                }
            }
        } catch {
            self.ripperError = error.localizedDescription
        }
    }

    public func refreshHandBrake() async {
        guard settings.showHandBrakeModule else { return }
        if settings.demoModeEnabled {
            applyDemoData()
            return
        }

        guard settings.handBrake.enabled else {
            handBrakeSnapshot = nil
            handBrakeError = nil
            return
        }

        guard settings.isHandBrakeConfigured else {
            handBrakeSnapshot = nil
            handBrakeError = nil
            return
        }

        isRefreshingHandBrake = true
        defer { isRefreshingHandBrake = false }

        do {
            let result = try await handBrakeService.poll(
                config: settings.handBrake,
                apiKey: handBrakeAPIKey
            )
            self.handBrakeSnapshot = result.snapshot
            self.handBrakeError = nil

            if settings.handBrake.notifyOnCompletion {
                for event in result.newlyCompleted {
                    _ = await notificationService.sendNotification(
                        title: "RackTray — Encode Complete",
                        subtitle: "HandBrake Server",
                        body: "\(event.title) finished transcoding."
                    )
                }
            }
        } catch {
            self.handBrakeError = error.localizedDescription
        }
    }

    // MARK: - Settings Persistence & Tests

    public func saveSettings() {
        syncAllEndpointPartsToSettings()
        do {
            try settingsStore.saveSettings(settings)
            try settingsStore.saveProxmoxTokenSecret(proxmoxTokenSecret)
            try settingsStore.saveRipperAPIKey(ripperAPIKey)
            try settingsStore.saveHandBrakeAPIKey(handBrakeAPIKey)
            settingsBannerIsError = false
            settingsBannerMessage = "Settings saved to config.json & Keychain."
            Task {
                await ripperService.resetTracking()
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

        do {
            let summary = try await ripperService.testConnection(
                mode: settings.ripperMode,
                endpointURL: settings.ripperEndpointURL,
                apiKey: ripperAPIKey,
                allowSelfSignedCerts: settings.ripperAllowSelfSignedCerts,
                logPath: settings.ripperLogPath
            )
            armTestSucceeded = true
            armTestResultMessage = summary
        } catch {
            armTestSucceeded = false
            armTestResultMessage = error.localizedDescription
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
            body: "Disc ripper & offload alerts are active."
        )
        notificationTestFeedback = result.detail
    }

    // MARK: - One-Way Offload (`rsync -avh --progress`, NO `--delete`)

    public var rsyncCommandPreview: String {
        do {
            let invocation = try RsyncCommandBuilder.build(config: settings.offload, validateFilesystem: false)
            return invocation.humanReadableCommand
        } catch {
            return "rsync -avh --progress <source>/ <destination>"
        }
    }

    public func startOffload(mode: OffloadTransferMode = .oneWayBackup) {
        guard !offloadState.isRunning else { return }

        let config = settings.offload
        let notify = settings.notifyOnOffloadCompletion
        activeOffloadMode = mode
        offloadState = .running(RsyncProgress())

        offloadTask?.cancel()
        offloadTask = Task { [weak self] in
            guard let self else { return }
            await self.offloadService.runOffload(config: config, mode: mode) { [weak self] event in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch event {
                    case .progress(let progress):
                        self.offloadState = .running(progress)
                    case .completed(let summary, let filesCount, let skippedItems):
                        self.offloadState = .succeeded(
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
                            let subtitle = isCleanup ? "One-Time Server Cleanup" : "One-Way Folder Backup"
                            Task {
                                _ = await self.notificationService.sendNotification(
                                    title: title,
                                    subtitle: subtitle,
                                    body: summary
                                )
                            }
                        }
                    case .cancelled:
                        self.offloadState = .cancelled(at: Date())
                    case .failed(let message, let troubleItems, let errorLog):
                        self.offloadState = .failed(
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

    public func startServerCleanupSync() {
        startOffload(mode: .serverCleanup)
    }

    public func cancelOffload() {
        Task {
            await offloadService.cancel()
        }
    }

    public func isBackupPatternExcluded(_ pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return settings.offload.excludePatterns.contains(where: { existing in
            let normExisting = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            return normExisting == trimmed || normExisting == trimmed + "/" || normExisting + "/" == trimmed
        })
    }

    public func addBackupExcludePatterns(_ patterns: [String], retryAfter: Bool = false) {
        var changed = false
        for raw in patterns {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !isBackupPatternExcluded(trimmed) else { continue }
            settings.offload.excludePatterns.append(trimmed)
            changed = true
        }
        if changed {
            try? settingsStore.saveSettings(settings)
        }
        if retryAfter {
            startOffload()
        }
    }

    public func removeBackupExcludePattern(_ pattern: String) {
        settings.offload.excludePatterns.removeAll { $0 == pattern }
        try? settingsStore.saveSettings(settings)
    }

    public func addMacOSHomeDefaultExcludes() {
        addBackupExcludePatterns(OffloadConfig.macOSHomeDefaultExcludes, retryAfter: false)
    }

    // MARK: - Demo Mode

    private func applyDemoData() {
        proxmoxError = nil
        ripperError = nil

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
                memoryUsedBytes: 12_884_901_888,   // 12 GiB
                memoryTotalBytes: 34_359_738_368,  // 32 GiB
                uptimeSeconds: 812_400,            // ~9d 9h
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
                memoryUsedBytes: 42_949_672_960,   // 40 GiB
                memoryTotalBytes: 68_719_476_736,  // 64 GiB
                uptimeSeconds: 1_942_800,          // ~22d 11h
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

        if settings.handBrake.enabled {
            ripperSnapshot = RipperSnapshot(
                jobs: [
                    RipJob(
                        id: "demo-arm-42",
                        title: "Dune: Part Two (2024)",
                        discType: "BLU-RAY",
                        stage: .ripping,
                        progressPercent: 42.0,
                        eta: "00h09m15s",
                        detailLine: "MakeMKV · Raspberry Pi Optical Drive",
                        updatedAt: Date()
                    )
                ],
                sourceDescription: "arm-pi.local",
                checkedAt: Date()
            )
            handBrakeSnapshot = RipperSnapshot(
                jobs: [
                    RipJob(
                        id: "demo-hb-99",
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
                sourceDescription: "pve-homelab/handbrake",
                checkedAt: Date()
            )
        } else {
            ripperSnapshot = RipperSnapshot(
                jobs: [
                    RipJob(
                        id: "demo-arm-42",
                        title: "Dune: Part Two (2024)",
                        discType: "BLU-RAY",
                        stage: .transcoding,
                        progressPercent: 68.4,
                        fps: 112.5,
                        eta: "00h11m24s",
                        detailLine: "HandBrakeCLI · H.265 10-bit NVENC · Task 1 of 1",
                        updatedAt: Date()
                    )
                ],
                sourceDescription: "demo-arm.local",
                checkedAt: Date()
            )
            handBrakeSnapshot = nil
        }
        handBrakeError = nil
    }
}
