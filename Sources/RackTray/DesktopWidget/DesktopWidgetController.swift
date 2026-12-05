import AppKit
import RackTrayCore
import SwiftUI

/// Borderless, non-activating NSPanel that sits pinned on the macOS desktop layer (or floats if requested).
private final class DesktopWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages the lifecycle, desktop-layer pinning, smooth dragging, size, and remembered screen position
/// of RackTray's Desktop Glass Widget.
@MainActor
public final class DesktopWidgetController: NSObject {
    private let viewModel: HUDViewModel
    private var panel: DesktopWidgetPanel?
    private var hostingController: NSHostingController<DesktopWidgetView>?
    private var dragInitialOrigin: NSPoint?

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
        super.init()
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
        viewModel.saveDesktopWidgetPosition(
            x: Double(panel.frame.origin.x),
            y: Double(panel.frame.origin.y)
        )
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
            viewModel.saveDesktopWidgetPosition(x: Double(clamped.origin.x), y: Double(clamped.origin.y))
        }

        if !panel.isVisible {
            panel.orderFront(nil)
        }
    }

    private func createPanel(config: DesktopWidgetConfig) {
        let dims = config.size.dimensions
        let size = NSSize(width: dims.width, height: dims.height)
        let origin = initialOrigin(for: size, config: config)
        let frame = clampedToVisibleScreen(NSRect(origin: origin, size: size))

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
    }

    private func initialOrigin(for size: NSSize, config: DesktopWidgetConfig) -> NSPoint {
        if let x = config.originX, let y = config.originY {
            return NSPoint(x: x, y: y)
        }
        // Default neatly in the top-right corner of the primary desktop with 24pt margin
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(
            x: visible.maxX - size.width - 24,
            y: visible.maxY - size.height - 24
        )
    }

    private func clampedToVisibleScreen(_ frame: NSRect) -> NSRect {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(center) })
            ?? NSScreen.screens.first(where: { $0.visibleFrame.intersects(frame) })
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return frame }

        var result = frame
        if result.maxX > visible.maxX { result.origin.x = visible.maxX - result.width }
        if result.minX < visible.minX { result.origin.x = visible.minX }
        if result.maxY > visible.maxY { result.origin.y = visible.maxY - result.height }
        if result.minY < visible.minY { result.origin.y = visible.minY }
        return result
    }
}
