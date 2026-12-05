import AppKit
import RackTrayCore
import SwiftUI

/// Presents the First-Time Setup Wizard (and an optional confirmation prompt with Return / Esc keybinds).
@MainActor
public final class SetupWizardController: NSObject, NSWindowDelegate {
    private let viewModel: HUDViewModel
    private var window: NSWindow?
    private var confirmWindow: NSWindow?

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
        super.init()
    }

    /// Shows a crisp confirmation popup with Return (Yes) and Esc (No) keybinds before reopening the wizard.
    public func confirmAndPresent() {
        if let existing = confirmWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let size = NSSize(width: 380, height: 176)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)

        let dialog = NSWindow(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        dialog.titleVisibility = .hidden
        dialog.titlebarAppearsTransparent = true
        dialog.standardWindowButton(.closeButton)?.isHidden = true
        dialog.standardWindowButton(.miniaturizeButton)?.isHidden = true
        dialog.standardWindowButton(.zoomButton)?.isHidden = true
        dialog.isMovableByWindowBackground = true
        dialog.isReleasedWhenClosed = false
        dialog.level = .floating
        dialog.appearance = RackTrayPalette.nsAppearance(for: viewModel.settings.appearanceMode)

        let confirmView = SetupWizardConfirmView(
            palette: viewModel.themePalette,
            onCancel: { [weak self] in
                self?.dismissConfirm()
            },
            onConfirm: { [weak self] in
                self?.dismissConfirm()
                self?.present()
            }
        )
        dialog.contentViewController = NSHostingController(rootView: confirmView)

        self.confirmWindow = dialog
        dialog.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func dismissConfirm() {
        confirmWindow?.orderOut(nil)
        confirmWindow = nil
    }

    public func present() {
        dismissConfirm()
        if let existing = window {
            existing.appearance = RackTrayPalette.nsAppearance(for: viewModel.settings.appearanceMode)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let size = NSSize(width: 580, height: 540)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: screen.midX - size.width / 2,
            y: screen.midY - size.height / 2
        )

        let wizardWindow = NSWindow(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        wizardWindow.titleVisibility = .hidden
        wizardWindow.titlebarAppearsTransparent = true
        wizardWindow.standardWindowButton(.closeButton)?.isHidden = true
        wizardWindow.standardWindowButton(.miniaturizeButton)?.isHidden = true
        wizardWindow.standardWindowButton(.zoomButton)?.isHidden = true
        wizardWindow.isMovableByWindowBackground = true
        wizardWindow.isOpaque = false
        wizardWindow.backgroundColor = .clear
        wizardWindow.hasShadow = true
        wizardWindow.isReleasedWhenClosed = false
        wizardWindow.delegate = self
        wizardWindow.appearance = NSAppearance(named: .darkAqua)

        let rootView = SetupWizardView(
            viewModel: viewModel,
            onDismiss: { [weak self] openPopover in
                self?.close(openPopoverAfter: openPopover)
            }
        )
        let hosting = NSHostingController(rootView: rootView)
        wizardWindow.contentViewController = hosting

        self.window = wizardWindow
        wizardWindow.makeKeyAndOrderFront(nil)
        wizardWindow.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func syncAppearance() {
        let appearance = RackTrayPalette.nsAppearance(for: viewModel.settings.appearanceMode)
        window?.appearance = NSAppearance(named: .darkAqua)
        confirmWindow?.appearance = appearance
    }

    public func close(openPopoverAfter: Bool = false) {
        if !viewModel.settings.hasCompletedOnboarding {
            viewModel.completeOnboarding()
        }
        window?.orderOut(nil)
        window = nil
        if openPopoverAfter {
            viewModel.onRequestOpenPopover?()
        }
    }

    public func windowWillClose(_ notification: Notification) {
        if !viewModel.settings.hasCompletedOnboarding {
            viewModel.completeOnboarding()
        }
        window = nil
    }
}

private struct SetupWizardConfirmView: View {
    let palette: RackTrayPalette
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [palette.primary, palette.secondary],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 40, height: 40)
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Run the Setup Wizard?")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    Text("Your existing configuration will be pre-filled so you can review, update, or skip modules.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 10) {
                Spacer()

                Button(action: onCancel) {
                    HStack(spacing: 6) {
                        Text("No")
                            .font(.system(size: 12, weight: .medium))
                        keycapBadge(symbol: "escape", fallback: "Esc")
                    }
                    .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .keyboardShortcut(.cancelAction)

                Button(action: onConfirm) {
                    HStack(spacing: 6) {
                        Text("Yes")
                            .font(.system(size: 12, weight: .semibold))
                        keycapBadge(symbol: "return", fallback: "↵")
                    }
                    .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)
                .controlSize(.regular)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 18)
        .frame(width: 380, height: 176)
        .background(.ultraThinMaterial)
    }

    private func keycapBadge(symbol: String, fallback: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 9.5, weight: .bold))
            .padding(.horizontal, 4.5)
            .padding(.vertical, 2)
            .background(.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}
