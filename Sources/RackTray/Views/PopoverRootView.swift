import AppKit
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

private struct DashboardContentHeightKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

public struct PopoverRootView: View {
    @Bindable var viewModel: HUDViewModel

    @ViewState private var dragStartMouse: NSPoint?
    @ViewState private var dragStartSize: CGSize?
    @ViewState private var isDraggingResize = false
    @ViewState private var measuredScrollContentHeight: CGFloat = 0

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 10) {
                topBar
                dashboardContent
            }
            .padding(12)
            .padding(.bottom, 8)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)

            resizeGrip
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipped()
    }

    @ViewBuilder
    private var dashboardContent: some View {
        if viewModel.settings.enableAdditionalShortcuts || viewModel.settings.hasAnyVisibleModule {
            ScrollView {
                VStack(spacing: 10) {
                    if viewModel.settings.enableAdditionalShortcuts {
                        ShortcutsSectionView(viewModel: viewModel)
                    }
                    if viewModel.settings.showProxmoxModule {
                        ProxmoxSectionView(viewModel: viewModel)
                    }
                    if viewModel.settings.showRipperModule {
                        RipperSectionView(viewModel: viewModel)
                    }
                    if viewModel.settings.showEngramModule {
                        EngramSectionView(viewModel: viewModel)
                    }
                    if viewModel.settings.showHandBrakeModule && viewModel.settings.hasAnyEnabledHandBrake {
                        HandBrakeSectionView(viewModel: viewModel)
                    }
                    if viewModel.settings.showBackupModule {
                        OffloadSectionView(viewModel: viewModel)
                    }
                }
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity)
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .preference(key: DashboardContentHeightKey.self, value: proxy.size.height)
                    }
                )
            }
            .scrollIndicators(.automatic)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .onPreferenceChange(DashboardContentHeightKey.self) { contentHeight in
                guard contentHeight > 20, abs(contentHeight - measuredScrollContentHeight) > 1 else { return }
                measuredScrollContentHeight = contentHeight
                // Top bar (~34pt) + VStack spacing (10pt) + top/bottom padding (20pt) + subtle breathing room (6pt)
                let idealTotal = contentHeight + 70
                if !isDraggingResize {
                    viewModel.onContentIdealHeightChange?(idealTotal)
                }
            }
        } else {
            GlassCard {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("All modules are hidden")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Enable Proxmox, Disc Ripper, Engram, HandBrake, Backup, or Shortcuts in Settings.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Settings") {
                        viewModel.openSettings(section: .proxmox)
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
            .layoutPriority(1)

            VStack(alignment: .leading, spacing: 1) {
                Text("RackTray")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text("Homelab & Media Pipeline HUD")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 0, alignment: .leading)

            Spacer(minLength: 4)

            if let release = viewModel.updateState.availableRelease {
                Button {
                    viewModel.openSettings(section: .updates)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("v\(release.version.description)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(palette.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(palette.primary.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .focusEffectDisabled()
                .layoutPriority(1)
                .help("RackTray v\(release.version.description) is available — open Updates")
            }

            Button {
                Task { await viewModel.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .focusable(false)
            .focusEffectDisabled()
            .layoutPriority(1)
            .help("Refresh Now")

            Button {
                viewModel.openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .focusable(false)
            .focusEffectDisabled()
            .layoutPriority(1)
            .help("Open Settings Window")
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
                        let dx = mouse.x - startMouse.x
                        let dy = startMouse.y - mouse.y
                        let newWidth = min(max(startSize.width + dx, 360), 620)
                        let newHeight = min(max(startSize.height + dy, 340), 920)
                        viewModel.onPopoverSizeChange?(CGSize(width: newWidth, height: newHeight))
                    }
                    .onEnded { _ in
                        if let startMouse = dragStartMouse, let startSize = dragStartSize {
                            let mouse = NSEvent.mouseLocation
                            let dx = mouse.x - startMouse.x
                            let dy = startMouse.y - mouse.y
                            let finalW = min(max(startSize.width + dx, 360), 620)
                            let finalH = min(max(startSize.height + dy, 340), 920)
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
