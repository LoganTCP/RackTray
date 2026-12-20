import AppKit
import RackTrayCore
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

/// Top-of-HUD quick-launch browser shortcuts bar with sleek glass icon tiles (up to 10 shortcuts).
public struct ShortcutsSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let shortcuts = viewModel.settings.additionalShortcuts
        if shortcuts.isEmpty {
            unconfiguredCard
        } else {
            tileGrid(shortcuts)
                .onAppear {
                    viewModel.preloadShortcutFavicons()
                }
        }
    }

    private func tileGrid(_ shortcuts: [AdditionalShortcut]) -> some View {
        let columnCount = min(max(shortcuts.count, 1), 5)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: columnCount)

        return VStack(spacing: 6) {
            LazyVGrid(columns: columns, spacing: 7) {
                ForEach(shortcuts) { shortcut in
                    ShortcutGlassTile(
                        shortcut: shortcut,
                        favicon: viewModel.faviconImages[shortcut.id],
                        customImage: viewModel.customImage(for: shortcut),
                        accent: viewModel.themePalette.primary,
                        cardTint: viewModel.themePalette.cardTint,
                        onOpenURL: { url in
                            viewModel.openShortcutURL(url)
                        }
                    )
                    .onAppear {
                        viewModel.loadFaviconIfNeeded(for: shortcut)
                    }
                }
            }

            if let error = viewModel.shortcutActionError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        viewModel.shortcutActionError = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
    }

    private var unconfiguredCard: some View {
        GlassCard(tint: viewModel.themePalette.cardTint) {
            HStack(spacing: 10) {
                Image(systemName: "square.grid.3x2.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(viewModel.themePalette.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Configure Additional Shortcuts")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Pin up to 10 quick browser links or SMB server shares at the top of your HUD.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Configure") {
                    viewModel.openSettings(section: .shortcuts)
                }
                .buttonStyle(.borderedProminent)
                .tint(viewModel.themePalette.primary)
                .controlSize(.small)
            }
        }
    }
}

@MainActor
private final class ShareMenuDispatcher: NSObject {
    private let handlers: [() -> Void]

    init(handlers: [() -> Void]) {
        self.handlers = handlers
    }

    @objc func handleMenuItem(_ sender: NSMenuItem) {
        let idx = sender.tag
        guard idx >= 0 && idx < handlers.count else { return }
        handlers[idx]()
    }
}

@MainActor
private final class ShareMenuAnchorRef {
    weak var view: NSView?
    var activeDispatcher: ShareMenuDispatcher?
}

private struct ShareMenuAnchorView: NSViewRepresentable {
    let anchorRef: ShareMenuAnchorRef

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        anchorRef.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        anchorRef.view = nsView
    }
}

private struct ShortcutGlassTile: View {
    let shortcut: AdditionalShortcut
    let favicon: NSImage?
    let customImage: NSImage?
    let accent: Color
    let cardTint: Color?
    let onOpenURL: (URL) -> Void

    @ViewState private var isHovering = false
    @ViewState private var anchorRef = ShareMenuAnchorRef()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let shares = shortcut.resolvedSMBShares

        if shortcut.hasShareDropdown {
            Button {
                presentShareMenu(shares: shares)
            } label: {
                tileSurface(shape: shape, showDropdownIndicator: true)
                    .background(ShareMenuAnchorView(anchorRef: anchorRef))
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHovering = hovering
            }
            .help("\(shortcut.displayTitle)\nClick to choose an SMB share on \(shortcut.resolvedURL?.host ?? shortcut.urlString)")
        } else {
            Button {
                if let url = shortcut.primaryActionURL {
                    onOpenURL(url)
                }
            } label: {
                tileSurface(shape: shape, showDropdownIndicator: false)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHovering = hovering
            }
            .help(tileHelpText)
        }
    }

    private func presentShareMenu(shares: [(item: ShortcutShareItem, url: URL)]) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let iconConfig = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        let shareIcon = NSImage(
            systemSymbolName: "externaldrive.connected.to.line.below",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(iconConfig)

        let dispatcher = ShareMenuDispatcher(handlers: shares.map { entry in
            { onOpenURL(entry.url) }
        })
        anchorRef.activeDispatcher = dispatcher

        for (index, entry) in shares.enumerated() {
            let item = NSMenuItem(
                title: entry.item.displayName,
                action: #selector(ShareMenuDispatcher.handleMenuItem(_:)),
                keyEquivalent: ""
            )
            item.tag = index
            item.target = dispatcher
            item.image = shareIcon
            menu.addItem(item)
        }

        NSApp.activate(ignoringOtherApps: true)
        if let anchorView = anchorRef.view {
            let popupY: CGFloat = anchorView.isFlipped ? anchorView.bounds.maxY + 4 : anchorView.bounds.minY - 4
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: popupY), in: anchorView)
        } else if let event = NSApp.currentEvent, let contentView = event.window?.contentView {
            let point = contentView.convert(event.locationInWindow, from: nil)
            menu.popUp(positioning: nil, at: point, in: contentView)
        }
    }

    private var tileHelpText: String {
        if shortcut.isSMBShortcut {
            let target = shortcut.primaryActionURL?.absoluteString ?? shortcut.urlString
            return "\(shortcut.displayTitle)\nMount & open in Finder: \(target)"
        }
        return "\(shortcut.displayTitle)\n\(shortcut.urlString)"
    }

    private func tileSurface(shape: RoundedRectangle, showDropdownIndicator: Bool) -> some View {
        VStack(spacing: 4) {
            iconContent
                .frame(width: 24, height: 24)
            HStack(spacing: 2) {
                Text(shortcut.displayTitle)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(isHovering ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if showDropdownIndicator {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.secondary.opacity(0.85))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(tileBackground(shape: shape))
        .overlay(
            shape.strokeBorder(
                isHovering ? accent.opacity(0.60) : Color.white.opacity(0.18),
                lineWidth: isHovering ? 1.1 : 0.7
            )
        )
        .animation(.easeOut(duration: 0.14), value: isHovering)
    }

    @ViewBuilder
    private func tileBackground(shape: RoundedRectangle) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            shape
                .fill(isHovering ? accent.opacity(0.14) : (cardTint ?? Color.primary.opacity(0.05)))
                .glassEffect(.regular, in: shape)
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay(shape.fill(isHovering ? accent.opacity(0.14) : (cardTint ?? Color.clear)))
        }
        #else
        shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(isHovering ? accent.opacity(0.14) : (cardTint ?? Color.clear)))
        #endif
    }

    @ViewBuilder
    private var iconContent: some View {
        switch shortcut.iconKind {
        case .customImage:
            if let customImage {
                Image(nsImage: customImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                fallbackSymbol
            }
        case .favicon:
            if let favicon {
                Image(nsImage: favicon)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                fallbackSymbol
            }
        case .sfSymbol:
            fallbackSymbol
        }
    }

    private var fallbackSymbol: some View {
        Image(systemName: shortcut.symbolName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isHovering ? accent : .primary)
    }
}
