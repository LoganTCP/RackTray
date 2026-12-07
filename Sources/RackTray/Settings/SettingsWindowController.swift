import AppKit
import Observation
import RackTrayCore
import SwiftUI

@MainActor
@Observable
public final class SettingsNavigationState {
    public var selectedSection: SettingsSection = .lookAndFeel
    public var scrollTarget: SettingsSection?
    public var scrollNonce: Int = 0

    public func jumpTo(_ section: SettingsSection) {
        selectedSection = section
        scrollTarget = section
        scrollNonce &+= 1
    }
}

/// Manages the dedicated native macOS Settings window (with standard traffic lights and top-left menu bar).
@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let viewModel: HUDViewModel
    private let navigation = SettingsNavigationState()
    private var window: NSWindow?
    private var hostingController: NSHostingController<SettingsWindowView>?

    public var isOpen: Bool {
        window?.isVisible == true
    }

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
        super.init()
    }

    public func present(section: SettingsSection? = nil) {
        // Temporarily promote to .regular while Settings is open so macOS displays RackTray's
        // top-left application menu bar (File -> Close Window, Help -> About RackTray, etc.).
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }

        if let existing = window {
            syncAppearance()
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            if let section {
                navigation.jumpTo(section)
            }
            return
        }

        let size = NSSize(width: 820, height: 640)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: screen.midX - size.width / 2,
            y: screen.midY - size.height / 2
        )

        let settingsWindow = NSWindow(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        settingsWindow.title = "RackTray Settings"
        settingsWindow.minSize = NSSize(width: 680, height: 480)
        settingsWindow.isReleasedWhenClosed = false
        settingsWindow.delegate = self
        settingsWindow.tabbingMode = .disallowed

        let appearance = RackTrayPalette.nsAppearance(for: viewModel.settings.appearanceMode)
        settingsWindow.appearance = appearance

        let rootView = SettingsWindowView(viewModel: viewModel, navigation: navigation)
        let host = NSHostingController(rootView: rootView)
        host.sizingOptions = []
        host.view.appearance = appearance
        settingsWindow.contentViewController = host
        settingsWindow.setContentSize(size)
        settingsWindow.center()

        self.hostingController = host
        self.window = settingsWindow

        settingsWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let section {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(40))
                self?.navigation.jumpTo(section)
            }
        }
    }

    public func close() {
        window?.performClose(nil)
    }

    public func syncAppearance() {
        let appearance = RackTrayPalette.nsAppearance(for: viewModel.settings.appearanceMode)
        window?.appearance = appearance
        hostingController?.view.appearance = appearance
        hostingController?.view.needsDisplay = true
    }

    public func windowWillClose(_ notification: Notification) {
        // Immediately return to Dock-free menu bar accessory mode once the Settings window closes.
        // (Do not scan NSApp.windows because macOS keeps NSStatusBarWindow visible at all times.)
        NSApp.setActivationPolicy(.accessory)
    }
}
