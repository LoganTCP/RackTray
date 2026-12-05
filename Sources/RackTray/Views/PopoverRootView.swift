import AppKit
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

public struct PopoverRootView: View {
    @Bindable var viewModel: HUDViewModel

    @ViewState private var dragStartMouse: NSPoint?
    @ViewState private var dragStartSize: CGSize?
    @ViewState private var isDraggingResize = false

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 10) {
                topBar

                if viewModel.activeTab == .dashboard {
                    dashboardContent
                } else {
                    SettingsView(viewModel: viewModel)
                }
            }
            .padding(12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            resizeGrip
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var dashboardContent: some View {
        if viewModel.settings.hasAnyVisibleModule {
            ScrollView {
                VStack(spacing: 10) {
                    if viewModel.settings.showProxmoxModule {
                        ProxmoxSectionView(viewModel: viewModel)
                    }
                    if viewModel.settings.showRipperModule {
                        RipperSectionView(viewModel: viewModel)
                    }
                    if viewModel.settings.handBrake.enabled && viewModel.settings.showHandBrakeModule {
                        HandBrakeSectionView(viewModel: viewModel)
                    }
                    if viewModel.settings.showBackupModule {
                        OffloadSectionView(viewModel: viewModel)
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.automatic)
            // Disable fixedSize while actively dragging so even the very first drag resizes smoothly
            .fixedSize(
                horizontal: false,
                vertical: !isDraggingResize && viewModel.settings.popoverHeight == 0 && !viewModel.showAllContainers
            )
        } else {
            GlassCard {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("All modules are hidden")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Enable Proxmox, Disc Ripper, or Folder Backup in Settings.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Settings") {
                        viewModel.activeTab = .settings
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }

    private var topBar: some View {
        let palette = viewModel.themePalette
        return HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [palette.primary.opacity(0.92), palette.secondary.opacity(0.88)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 26, height: 26)
                Image(systemName: viewModel.settings.menuBarIcon.symbolName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("RackTray")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                Text(viewModel.activeTab == .dashboard ? "Homelab & Media Pipeline HUD" : "Preferences & Credentials")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if viewModel.activeTab == .dashboard {
                Button {
                    Task { await viewModel.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Refresh Now")
            }

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    viewModel.settingsBannerMessage = nil
                    viewModel.activeTab = (viewModel.activeTab == .dashboard) ? .settings : .dashboard
                }
            } label: {
                Image(systemName: viewModel.activeTab == .dashboard ? "gearshape.fill" : "chevron.left")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(viewModel.activeTab == .dashboard ? "Open Settings" : "Back to HUD")
        }
        .padding(.bottom, 2)
    }

    /// Resizes the native NSPopover window itself using absolute screen coordinates (`NSEvent.mouseLocation`)
    /// so there is zero coordinate-space feedback or content clipping.
    private var resizeGrip: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 8.5, weight: .bold))
            .rotationEffect(.degrees(-45))
            .foregroundStyle(.secondary.opacity(0.6))
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
            .help("Drag to resize window · Double-click to auto-fit")
            .onTapGesture(count: 2) {
                viewModel.onResetPopoverSize?()
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { _ in
                        let mouse = NSEvent.mouseLocation
                        if dragStartMouse == nil {
                            isDraggingResize = true
                            dragStartMouse = mouse
                            dragStartSize = viewModel.onGetCurrentPopoverSize?()
                                ?? CGSize(width: viewModel.settings.popoverWidth, height: max(viewModel.settings.popoverHeight, 640))
                        }
                        guard let startMouse = dragStartMouse, let startSize = dragStartSize else { return }
                        // Screen coordinates: +x goes right; -y goes down (so moving cursor down increases popover height)
                        let dx = mouse.x - startMouse.x
                        let dy = startMouse.y - mouse.y
                        let newWidth = min(max(startSize.width + dx, 380), 620)
                        let newHeight = min(max(startSize.height + dy, 380), 920)
                        viewModel.onPopoverSizeChange?(CGSize(width: newWidth, height: newHeight))
                    }
                    .onEnded { _ in
                        if let startMouse = dragStartMouse, let startSize = dragStartSize {
                            let mouse = NSEvent.mouseLocation
                            let dx = mouse.x - startMouse.x
                            let dy = startMouse.y - mouse.y
                            let finalW = min(max(startSize.width + dx, 380), 620)
                            let finalH = min(max(startSize.height + dy, 380), 920)
                            viewModel.savePopoverDimensions(width: Double(finalW), height: Double(finalH))
                        }
                        dragStartMouse = nil
                        dragStartSize = nil
                        isDraggingResize = false
                    }
            )
            .padding(3)
    }
}
