import AppKit
import Observation
import RackTrayCore
import SwiftUI

@MainActor
final class RackTrayAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let viewModel = HUDViewModel()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var hostingController: NSHostingController<PopoverRootView>!
    private var desktopWidgetController: DesktopWidgetController!
    private var setupWizardController: SetupWizardController!
    private var settingsWindowController: SettingsWindowController!
    private var globalOutsideClickMonitor: Any?
    private var localOutsideClickMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?
    private var isModalPickerOpen = false
    private var lastMeasuredIdealHeight: CGFloat = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep RackTray strictly in the macOS menu bar with no Dock icon
        NSApplication.shared.setActivationPolicy(.accessory)
        setupMainMenu()

        setupPopover()
        setupStatusItem()
        desktopWidgetController = DesktopWidgetController(viewModel: viewModel)
        setupWizardController = SetupWizardController(viewModel: viewModel)
        settingsWindowController = SettingsWindowController(viewModel: viewModel)
        wireViewModelCallbacks()

        viewModel.startMonitoring()
        applyAppearance()
        desktopWidgetController.syncWithSettings()
        observeMenuBarAppearance()

        if !viewModel.settings.hasCompletedOnboarding {
            setupWizardController.present()
        }
    }

    // MARK: - Native macOS Application Menu Bar (shown next to Apple logo when Settings is open)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu ("RackTray")
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "RackTray")
        let aboutAppItem = NSMenuItem(title: "About RackTray", action: #selector(menuOpenAbout), keyEquivalent: "")
        aboutAppItem.target = self
        appMenu.addItem(aboutAppItem)
        let appCheckUpdatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(menuCheckForUpdates), keyEquivalent: "")
        appCheckUpdatesItem.target = self
        appMenu.addItem(appCheckUpdatesItem)
        appMenu.addItem(.separator())
        let prefsItem = NSMenuItem(title: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        prefsItem.target = self
        appMenu.addItem(prefsItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit RackTray", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File menu ("Close Window" Cmd+W)
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit menu (enables Cut/Copy/Paste/Select All in Settings text fields)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        // Help menu ("About RackTray" + Check for Updates + Wiki + GitHub)
        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        let helpAboutItem = NSMenuItem(title: "About RackTray", action: #selector(menuOpenAbout), keyEquivalent: "")
        helpAboutItem.target = self
        helpMenu.addItem(helpAboutItem)
        let helpUpdatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(menuCheckForUpdates), keyEquivalent: "")
        helpUpdatesItem.target = self
        helpMenu.addItem(helpUpdatesItem)
        helpMenu.addItem(.separator())
        let wikiItem = NSMenuItem(title: "RackTray Wiki", action: #selector(menuOpenWiki), keyEquivalent: "")
        wikiItem.target = self
        helpMenu.addItem(wikiItem)
        let githubItem = NSMenuItem(title: "GitHub Repository", action: #selector(menuOpenGitHub), keyEquivalent: "")
        githubItem.target = self
        helpMenu.addItem(githubItem)
        helpMenuItem.submenu = helpMenu
        mainMenu.addItem(helpMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Setup

    private func setupPopover() {
        let rootView = PopoverRootView(viewModel: viewModel)
        hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = hostingController
        popover.contentSize = initialPopoverSize()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }

        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageLeading
        updateStatusButton()
    }

    private func wireViewModelCallbacks() {
        viewModel.onPopoverSizeChange = { [weak self] size in
            self?.applyPopoverSize(size)
        }
        viewModel.onGetCurrentPopoverSize = { [weak self] in
            guard let self else { return CGSize(width: 412, height: 640) }
            return self.popover.contentSize
        }
        viewModel.onRequestAutoFit = { [weak self] in
            self?.autoFitPopoverIfNeeded(force: false)
        }
        viewModel.onResetPopoverSize = { [weak self] in
            self?.resetPopoverSize()
        }
        viewModel.onModalPickerStateChange = { [weak self] isOpen in
            // Prevent the transient popover from closing while NSOpenPanel / NSAlert is presented
            self?.isModalPickerOpen = isOpen
            self?.popover.behavior = isOpen ? .applicationDefined : .transient
        }
        viewModel.onDesktopWidgetChanged = { [weak self] in
            self?.desktopWidgetController?.syncWithSettings()
        }
        viewModel.onDesktopWidgetDragStart = { [weak self] in
            self?.desktopWidgetController?.beginDrag()
        }
        viewModel.onDesktopWidgetDragMove = { [weak self] dx, dy in
            self?.desktopWidgetController?.updateDrag(deltaX: dx, deltaY: dy)
        }
        viewModel.onDesktopWidgetDragEnd = { [weak self] in
            self?.desktopWidgetController?.endDrag()
        }
        viewModel.onLookAndFeelChanged = { [weak self] in
            self?.applyAppearance()
            self?.updateStatusButton()
        }
        viewModel.onRequestOpenWizard = { [weak self] in
            if self?.popover.isShown == true {
                self?.popover.performClose(nil)
            }
            self?.setupWizardController?.confirmAndPresent()
        }
        viewModel.onRequestOpenPopover = { [weak self] in
            self?.viewModel.activeTab = .dashboard
            self?.showPopover()
        }
        viewModel.onRequestClosePopover = { [weak self] in
            self?.closePopover()
        }
        viewModel.onRequestOpenSettings = { [weak self] section in
            self?.closePopover()
            self?.setupMainMenu()
            self?.settingsWindowController?.present(section: section)
        }
        viewModel.onContentIdealHeightChange = { [weak self] idealHeight in
            guard let self else { return }
            self.lastMeasuredIdealHeight = idealHeight
            if self.popover.isShown && self.viewModel.settings.popoverHeight == 0 {
                self.autoFitPopoverIfNeeded(force: false)
            }
        }
    }

    private func applyAppearance() {
        let appearance = RackTrayPalette.nsAppearance(for: viewModel.settings.appearanceMode)
        // Drive appearance via AppKit NSAppearance (nil = live macOS system appearance) rather than
        // SwiftUI .preferredColorScheme(nil), which can leave hosted views stuck in Light mode on macOS.
        NSApp.appearance = appearance
        popover?.appearance = appearance
        hostingController?.view.appearance = appearance
        hostingController?.view.needsDisplay = true
        desktopWidgetController?.syncWithSettings()
        setupWizardController?.syncAppearance()
        settingsWindowController?.syncAppearance()
    }

    // MARK: - Reactive Menu Bar Icon & Auto-Fit Observation

    private func observeMenuBarAppearance() {
        withObservationTracking {
            _ = viewModel.menuBarSymbolName
            _ = viewModel.menuBarBadgeText
            _ = viewModel.activeTab
            _ = viewModel.showAllContainers
            _ = viewModel.showRsyncLog
            _ = viewModel.expandedRsyncLogProfileIDs
            _ = viewModel.settings.showProxmoxModule
            _ = viewModel.settings.showRipperModule
            _ = viewModel.settings.showEngramModule
            _ = viewModel.settings.showHandBrakeModule
            _ = viewModel.settings.showBackupModule
            _ = viewModel.settings.enableAdditionalShortcuts
            _ = viewModel.settings.additionalShortcuts
            _ = viewModel.settings.armInstances
            _ = viewModel.settings.engramInstances
            _ = viewModel.settings.handBrakeInstances
            _ = viewModel.settings.backupProfiles
            _ = viewModel.settings.menuBarIcon
            _ = viewModel.settings.appearanceMode
            _ = viewModel.settings.themePreset
            _ = viewModel.proxmoxSnapshot
            _ = viewModel.proxmoxError
            _ = viewModel.armSnapshots
            _ = viewModel.armErrors
            _ = viewModel.engramSnapshots
            _ = viewModel.engramErrors
            _ = viewModel.handBrakeSnapshots
            _ = viewModel.handBrakeErrors
            _ = viewModel.backupStates
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateStatusButton()
                if self.popover.isShown && self.viewModel.settings.popoverHeight == 0 {
                    // Yield one runloop tick so SwiftUI finishes laying out updated views before measuring
                    try? await Task.sleep(for: .milliseconds(30))
                    self.autoFitPopoverIfNeeded(force: false)
                }
                self.observeMenuBarAppearance()
            }
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
        let image = NSImage(
            systemSymbolName: viewModel.menuBarSymbolName,
            accessibilityDescription: "RackTray"
        )?.withSymbolConfiguration(symbolConfig)
        image?.isTemplate = true
        button.image = image

        if let badge = viewModel.menuBarBadgeText {
            button.title = " \(badge)"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        } else {
            button.title = ""
        }
    }

    // MARK: - Status Item Click & Right-Click Context Menu

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        let isRightClick = event.type == .rightMouseUp ||
            (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

        if isRightClick {
            if popover.isShown {
                popover.performClose(nil)
            }
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "Open RackTray", action: #selector(menuOpenHUD), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let refreshItem = NSMenuItem(title: "Refresh Now", action: #selector(menuRefreshNow), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let updateTitle: String
        if let release = viewModel.updateState.availableRelease {
            updateTitle = "Update Available (v\(release.version.description))…"
        } else {
            updateTitle = "Check for Updates…"
        }
        let checkUpdatesItem = NSMenuItem(title: updateTitle, action: #selector(menuCheckForUpdates), keyEquivalent: "")
        checkUpdatesItem.target = self
        menu.addItem(checkUpdatesItem)

        menu.addItem(.separator())

        let widgetItem = NSMenuItem(
            title: viewModel.settings.desktopWidget.enabled ? "Hide Desktop Widget" : "Show Desktop Widget",
            action: #selector(menuToggleDesktopWidget),
            keyEquivalent: ""
        )
        widgetItem.target = self
        menu.addItem(widgetItem)

        let resetSizeItem = NSMenuItem(title: "Reset Popover Size", action: #selector(menuResetSize), keyEquivalent: "")
        resetSizeItem.target = self
        menu.addItem(resetSizeItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit RackTray", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        // Clear menu immediately after pop-up so left-clicks continue opening the popover
        statusItem.menu = nil
    }

    @objc private func menuOpenHUD() {
        viewModel.activeTab = .dashboard
        showPopover()
    }

    @objc private func menuRefreshNow() {
        Task { await viewModel.refreshAll() }
    }

    @objc private func menuOpenSettings() {
        viewModel.openSettings(section: nil)
    }

    @objc private func menuOpenAbout() {
        viewModel.openSettings(section: .about)
    }

    @objc private func menuCheckForUpdates() {
        viewModel.openSettings(section: .updates)
        Task { await viewModel.checkForUpdates(userInitiated: true) }
    }

    @objc private func menuOpenWiki() {
        if let url = URL(string: "https://github.com/LoganTCP/RackTray/wiki") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func menuOpenGitHub() {
        if let url = URL(string: "https://github.com/LoganTCP/RackTray") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func menuToggleDesktopWidget() {
        var next = viewModel.settings.desktopWidget
        next.enabled.toggle()
        viewModel.updateDesktopWidget(next)
    }

    @objc private func menuResetSize() {
        resetPopoverSize()
    }

    @objc private func menuQuit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Popover Presentation & Sizing

    private func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func closePopover() {
        stopOutsideClickMonitoring()
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        stopOutsideClickMonitoring()
    }

    private func startOutsideClickMonitoring() {
        stopOutsideClickMonitoring()

        // Global monitor fires for clicks delivered to any other app / Desktop outside the popover
        globalOutsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.popover.isShown, !self.isModalPickerOpen else { return }
                self.closePopover()
            }
        }

        // Local monitor catches clicks on RackTray's own other windows (e.g. Desktop Widget) while ignoring
        // clicks inside the popover, on the menu bar status icon, or inside open popup menus.
        localOutsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.popover.isShown, !self.isModalPickerOpen else { return event }
            let popoverWindow = self.popover.contentViewController?.view.window
            let statusWindow = self.statusItem?.button?.window
            if let targetWindow = event.window {
                let isPopover = targetWindow === popoverWindow
                let isStatusItem = targetWindow === statusWindow
                let isMenuPopup = targetWindow.level.rawValue >= NSWindow.Level.popUpMenu.rawValue
                if !isPopover && !isStatusItem && !isMenuPopup {
                    self.closePopover()
                }
            }
            return event
        }

        // Also collapse the popover whenever another app takes focus (e.g. Finder / browser / Cmd+Tab)
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.popover.isShown, !self.isModalPickerOpen else { return }
                self.closePopover()
            }
        }
    }

    private func stopOutsideClickMonitoring() {
        if let monitor = globalOutsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalOutsideClickMonitor = nil
        }
        if let monitor = localOutsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            localOutsideClickMonitor = nil
        }
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            resignActiveObserver = nil
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            autoFitPopoverIfNeeded(force: false)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            // Make the popover window key so nested Menus open on first click,
            // then clear initialFirstResponder so the top-bar Refresh button does NOT stay highlighted.
            if let popoverWindow = popover.contentViewController?.view.window {
                popoverWindow.makeKey()
                popoverWindow.makeFirstResponder(nil)
            }
            startOutsideClickMonitoring()
            // Measure again once attached to its screen so auto-fit is pixel-accurate
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(35))
                guard let self else { return }
                self.autoFitPopoverIfNeeded(force: false)
                self.popover.contentViewController?.view.window?.makeFirstResponder(nil)
            }
        }
    }

    private var activeScreenVisibleFrame: CGRect {
        let screen = statusItem?.button?.window?.screen ?? NSScreen.main
        return screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private var maxScreenSafeHeight: CGFloat {
        let visibleHeight = activeScreenVisibleFrame.height
        return max(360, min(920, visibleHeight - 64))
    }

    private var maxScreenSafeWidth: CGFloat {
        let visibleWidth = activeScreenVisibleFrame.width
        return max(340, min(620, visibleWidth - 28))
    }

    private func clampedPopoverWidth(_ requested: CGFloat) -> CGFloat {
        let maxW = maxScreenSafeWidth
        let minW = min(380, maxW)
        return min(max(requested, minW), maxW)
    }

    private func initialPopoverSize() -> NSSize {
        let width = clampedPopoverWidth(CGFloat(viewModel.settings.popoverWidth))
        let maxH = maxScreenSafeHeight
        if viewModel.settings.popoverHeight > 0 {
            let height = CGFloat(min(max(viewModel.settings.popoverHeight, 340), Double(maxH)))
            return NSSize(width: width, height: height)
        }
        return NSSize(width: width, height: min(640, maxH))
    }

    private func applyPopoverSize(_ requested: CGSize) {
        let maxH = maxScreenSafeHeight
        let clampedW = clampedPopoverWidth(requested.width)
        let clampedH = min(max(requested.height, 340), maxH)
        popover.contentSize = NSSize(width: clampedW, height: clampedH)
    }

    private func autoFitPopoverIfNeeded(force: Bool) {
        let maxH = maxScreenSafeHeight
        let width = clampedPopoverWidth(CGFloat(viewModel.settings.popoverWidth))

        if !force && viewModel.settings.popoverHeight > 0 {
            let clampedH = CGFloat(min(max(viewModel.settings.popoverHeight, 340), Double(maxH)))
            popover.contentSize = NSSize(width: width, height: clampedH)
            return
        }

        if viewModel.activeTab == .settings {
            popover.contentSize = NSSize(width: width, height: min(700, maxH))
            return
        }

        // Prefer the measured ScrollView content height (never forces ScrollView to overflow NSPopover)
        let idealHeight: CGFloat
        if lastMeasuredIdealHeight > 120 {
            idealHeight = min(max(lastMeasuredIdealHeight, 260), maxH)
        } else {
            let measured = hostingController.sizeThatFits(in: CGSize(width: width, height: maxH))
            if measured.height > 120 {
                idealHeight = min(max(measured.height, 260), maxH)
            } else {
                idealHeight = min(640, maxH)
            }
        }
        popover.contentSize = NSSize(width: width, height: idealHeight)
    }

    private func resetPopoverSize() {
        viewModel.resetPopoverDimensions()
        autoFitPopoverIfNeeded(force: true)
    }
}

@main
struct RackTrayApp: App {
    @NSApplicationDelegateAdaptor(RackTrayAppDelegate.self) private var appDelegate

    var body: some Scene {
        // Menu bar UI is managed directly by RackTrayAppDelegate via NSStatusItem + NSPopover
        // (enabling native right-click context menu & true NSPopover window resizing).
        Settings {
            EmptyView()
        }
    }
}
