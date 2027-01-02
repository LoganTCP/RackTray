import AppKit
import RackTrayCore
import SwiftUI

/// Borderless, non-activating NSPanel that sits pinned on the macOS desktop layer (or floats if requested).
private final class DesktopWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages the lifecycle, desktop-layer pinning, smooth dragging, size, and normalized relative screen
/// position of RackTray's Desktop Glass Widget across laptop displays and external 4K monitors.
@MainActor
public final class DesktopWidgetController: NSObject {
    private let viewModel: HUDViewModel
    private var panel: DesktopWidgetPanel?
    private var hostingController: NSHostingController<DesktopWidgetView>?
    private var dragInitialOrigin: NSPoint?
    nonisolated(unsafe) private var screenChangeObserver: NSObjectProtocol?
    private var screenRepositionTask: Task<Void, Never>?

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
        super.init()
        registerScreenParametersObserver()
    }

    deinit {
        if let observer = screenChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func syncWithSettings() {
        let config = viewModel.settings.desktopWidget
        if config.enabled {
            showOrUpdate(config: config)
        } else {
            hide()
        }
    }

    public func hide() {
        panel?.orderOut(nil)
    }

    // MARK: - Live Screen Change Adaptation (MacBook <-> 4K Monitor)

    private func registerScreenParametersObserver() {
        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleRepositionForScreenChange()
            }
        }
    }

    private func scheduleRepositionForScreenChange() {
        // Debounce rapid multi-step display reconfiguration notifications from macOS
        screenRepositionTask?.cancel()
        screenRepositionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self else { return }
            self.repositionForCurrentScreensIfNeeded()
        }
    }

    private func repositionForCurrentScreensIfNeeded() {
        guard let panel,
              panel.isVisible,
              dragInitialOrigin == nil,
              viewModel.settings.desktopWidget.enabled else {
            return
        }
        let config = viewModel.settings.desktopWidget
        let dims = config.size.dimensions
        let size = NSSize(width: dims.width, height: dims.height)
        let targetScreen = resolveTargetScreen(for: config)
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let nextOrigin: NSPoint
        if let rx = config.relativeX, let ry = config.relativeY {
            nextOrigin = DesktopWidgetPositioning.resolvedOrigin(
                forSize: size,
                inVisibleFrame: visible,
                relativeX: rx,
                relativeY: ry
            )
        } else {
            nextOrigin = DesktopWidgetPositioning.defaultTopRightOrigin(forSize: size, inVisibleFrame: visible)
        }

        // Apply the recomputed frame WITHOUT overwriting saved relativeX/relativeY so transient
        // display-handshake frames can never corrupt or drift the user's preferred position.
        let newFrame = NSRect(origin: nextOrigin, size: size)
        panel.setFrame(newFrame, display: true, animate: false)
    }

    // MARK: - Live Screen-Space Dragging (bypasses SwiftUI glassEffect mouseDown consumption)

    public func beginDrag() {
        guard let panel, !viewModel.settings.desktopWidget.locked else { return }
        dragInitialOrigin = panel.frame.origin
    }

    public func updateDrag(deltaX: CGFloat, deltaY: CGFloat) {
        guard let panel,
              let startOrigin = dragInitialOrigin,
              !viewModel.settings.desktopWidget.locked else { return }
        var nextFrame = panel.frame
        nextFrame.origin = NSPoint(x: startOrigin.x + deltaX, y: startOrigin.y + deltaY)
        panel.setFrameOrigin(clampedToVisibleScreen(nextFrame).origin)
    }

    public func endDrag() {
        guard let panel, dragInitialOrigin != nil else { return }
        dragInitialOrigin = nil
        persistCurrentFramePosition(panel.frame)
    }

    // MARK: - Panel Setup & Updates

    private func showOrUpdate(config: DesktopWidgetConfig) {
        let wasJustCreated = (panel == nil)
        if wasJustCreated {
            createPanel(config: config)
        }
        guard let panel else { return }

        let appearance = RackTrayPalette.nsAppearance(for: viewModel.settings.appearanceMode)
        panel.appearance = appearance
        hostingController?.view.appearance = appearance
        hostingController?.view.needsDisplay = true

        // Desktop layer sits right above desktop wallpaper & icons, behind all standard app windows
        let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.level = config.floatOnTop ? .floating : desktopLevel

        let dims = config.size.dimensions
        let targetSize = NSSize(width: dims.width, height: dims.height)
        if !wasJustCreated && (abs(panel.frame.width - targetSize.width) > 0.5 || abs(panel.frame.height - targetSize.height) > 0.5) {
            // Preserve top-left anchor when switching between Small / Medium / Large
            let oldFrame = panel.frame
            let newOriginY = oldFrame.maxY - targetSize.height
            let newFrame = NSRect(origin: NSPoint(x: oldFrame.minX, y: newOriginY), size: targetSize)
            let clamped = clampedToVisibleScreen(newFrame)
            panel.setFrame(clamped, display: true, animate: true)
            persistCurrentFramePosition(clamped)
        }

        if !panel.isVisible {
            panel.orderFront(nil)
        }
    }

    private func createPanel(config: DesktopWidgetConfig) {
        let dims = config.size.dimensions
        let size = NSSize(width: dims.width, height: dims.height)
        let (frame, shouldPersistMigratedRelative) = resolveInitialFrame(for: size, config: config)

        let newPanel = DesktopWidgetPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.hidesOnDeactivate = false
        newPanel.isMovableByWindowBackground = false
        newPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        newPanel.appearance = RackTrayPalette.nsAppearance(for: viewModel.settings.appearanceMode)

        let host = NSHostingController(rootView: DesktopWidgetView(viewModel: viewModel))
        // Prevent NSHostingController from shrinking the panel frame on attach (which previously shifted origin.y downward on each launch)
        host.sizingOptions = []
        host.view.wantsLayer = true
        host.view.layer?.backgroundColor = NSColor.clear.cgColor
        newPanel.contentViewController = host
        newPanel.setFrame(frame, display: false)

        self.hostingController = host
        self.panel = newPanel

        if shouldPersistMigratedRelative {
            persistCurrentFramePosition(frame)
        }
    }

    private func resolveInitialFrame(for size: NSSize, config: DesktopWidgetConfig) -> (frame: NSRect, shouldPersistRelative: Bool) {
        let targetScreen = resolveTargetScreen(for: config)
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        // 1. Prefer normalized relative position (adapts seamlessly across MacBook & 4K monitors)
        if let rx = config.relativeX, let ry = config.relativeY {
            let origin = DesktopWidgetPositioning.resolvedOrigin(
                forSize: size,
                inVisibleFrame: visible,
                relativeX: rx,
                relativeY: ry
            )
            return (NSRect(origin: origin, size: size), false)
        }

        // 2. Migrate legacy absolute originX/originY once into normalized relative coordinates
        if let x = config.originX, let y = config.originY {
            let rawFrame = NSRect(origin: NSPoint(x: x, y: y), size: size)
            let clamped = clampedToVisibleScreen(rawFrame)
            return (clamped, true)
        }

        // 3. First-time default: neat top-right corner with 24pt margin
        let defaultOrigin = DesktopWidgetPositioning.defaultTopRightOrigin(forSize: size, inVisibleFrame: visible)
        return (NSRect(origin: defaultOrigin, size: size), true)
    }

    private func resolveTargetScreen(for config: DesktopWidgetConfig) -> NSScreen? {
        if let preferred = config.preferredScreenName, !preferred.isEmpty,
           let matched = NSScreen.screens.first(where: { $0.localizedName == preferred }) {
            return matched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func screenContaining(_ frame: NSRect) -> NSScreen? {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        return NSScreen.screens.first(where: { $0.frame.contains(center) })
            ?? NSScreen.screens.first(where: { $0.visibleFrame.intersects(frame) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func persistCurrentFramePosition(_ frame: NSRect) {
        let screen = screenContaining(frame)
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let normalized = DesktopWidgetPositioning.normalizedPosition(forFrame: frame, inVisibleFrame: visible)
        viewModel.saveDesktopWidgetPosition(
            x: Double(frame.origin.x),
            y: Double(frame.origin.y),
            relativeX: normalized.relativeX,
            relativeY: normalized.relativeY,
            screenName: screen?.localizedName
        )
    }

    private func clampedToVisibleScreen(_ frame: NSRect) -> NSRect {
        guard let visible = screenContaining(frame)?.visibleFrame else { return frame }

        var result = frame
        if result.maxX > visible.maxX { result.origin.x = visible.maxX - result.width }
        if result.minX < visible.minX { result.origin.x = visible.minX }
        if result.maxY > visible.maxY { result.origin.y = visible.maxY - result.height }
        if result.minY < visible.minY { result.origin.y = visible.minY }
        return result
    }
}
