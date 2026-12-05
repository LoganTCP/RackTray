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

    public var ripperSnapshot: RipperSnapshot?
    public var ripperError: String?
    public var isRefreshingRipper: Bool = false

    public var handBrakeSnapshot: RipperSnapshot?
    public var handBrakeError: String?
    public var isRefreshingHandBrake: Bool = false

    public var offloadState: OffloadRunState = .idle

    // MARK: - Test Action Feedback

    public var isTestingProxmox: Bool = false
    public var proxmoxTestResultMessage: String?
    public var proxmoxTestSucceeded: Bool = false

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

    // MARK: - Services

    private let settingsStore: SettingsStore
    private let proxmoxService = ProxmoxService()
    private let ripperService = RipperMonitorService()
    private let handBrakeService = HandBrakeMonitorService()
    private let offloadService = RsyncOffloadService()
    private let notificationService = NotificationService()
    private let loginItemService = LoginItemService()

    private var pollingTask: Task<Void, Never>?
    private var offloadTask: Task<Void, Never>?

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

    // MARK: - Computed Menu Bar State

    public var menuBarSymbolName: String {
        if settings.showBackupModule, offloadState.isRunning {
            return "arrow.triangle.2.circlepath.circle.fill"
        }
        if settings.showRipperModule, let rip = ripperSnapshot?.primaryJob, rip.stage.isActive {
            return "opticaldisc.fill"
        }
        if settings.showHandBrakeModule, settings.handBrake.enabled, let hb = handBrakeSnapshot?.primaryJob, hb.stage.isActive {
            return "film.fill"
        }
        if settings.showProxmoxModule, proxmoxSnapshot?.hasZFSAlert == true {
            return "exclamationmark.triangle.fill"
        }
        return settings.menuBarIcon.symbolName
    }

    public var menuBarBadgeText: String? {
        if settings.showBackupModule, case .running(let progress) = offloadState, let pct = progress.filePercent {
            return "\(Int(pct.rounded()))%"
        }
        if settings.showRipperModule, let rip = ripperSnapshot?.primaryJob, rip.stage.isActive, let pct = rip.progressPercent {
            return "\(Int(pct.rounded()))%"
        }
        if settings.showHandBrakeModule, settings.handBrake.enabled, let hb = handBrakeSnapshot?.primaryJob, hb.stage.isActive, let pct = hb.progressPercent {
            return "\(Int(pct.rounded()))%"
        }
        return nil
    }

    // MARK: - Lifecycle & Polling

    public func startMonitoring() {
        Task {
            await notificationService.requestPermissionIfPossible()
        }
        restartPollingLoop()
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

    public func startOffload() {
        guard !offloadState.isRunning else { return }

        let config = settings.offload
        let notify = settings.notifyOnOffloadCompletion
        offloadState = .running(RsyncProgress())

        offloadTask?.cancel()
        offloadTask = Task { [weak self] in
            guard let self else { return }
            await self.offloadService.runOffload(config: config) { [weak self] event in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch event {
                    case .progress(let progress):
                        self.offloadState = .running(progress)
                    case .completed(let summary, let filesCount):
                        self.offloadState = .succeeded(
                            summary: summary,
                            completedAt: Date(),
                            filesCount: filesCount
                        )
                        if notify {
                            Task {
                                _ = await self.notificationService.sendNotification(
                                    title: "RackTray — Backup Complete",
                                    subtitle: "One-Way Folder Backup",
                                    body: summary
                                )
                            }
                        }
                    case .cancelled:
                        self.offloadState = .cancelled(at: Date())
                    case .failed(let message):
                        self.offloadState = .failed(message: message, at: Date())
                    }
                }
            }
        }
    }

    public func cancelOffload() {
        Task {
            await offloadService.cancel()
        }
    }

    // MARK: - Demo Mode

    private func applyDemoData() {
        proxmoxError = nil
        ripperError = nil

        proxmoxSnapshot = ProxmoxSnapshot(
            nodeName: "pve-homelab",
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
