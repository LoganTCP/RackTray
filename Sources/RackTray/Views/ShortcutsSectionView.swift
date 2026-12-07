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

        return LazyVGrid(columns: columns, spacing: 7) {
            ForEach(shortcuts) { shortcut in
                ShortcutGlassTile(
                    shortcut: shortcut,
                    favicon: viewModel.faviconImages[shortcut.id],
                    customImage: viewModel.customImage(for: shortcut),
                    accent: viewModel.themePalette.primary,
                    cardTint: viewModel.themePalette.cardTint
                ) {
                    if let url = shortcut.resolvedURL {
                        viewModel.openURLInBrowser(url)
                    }
                }
                .onAppear {
                    viewModel.loadFaviconIfNeeded(for: shortcut)
                }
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
                    Text("Pin up to 10 quick browser links at the top of your HUD.")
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

private struct ShortcutGlassTile: View {
    let shortcut: AdditionalShortcut
    let favicon: NSImage?
    let customImage: NSImage?
    let accent: Color
    let cardTint: Color?
    let action: () -> Void

    @ViewState private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)

        Button(action: action) {
            VStack(spacing: 4) {
                iconContent
                    .frame(width: 24, height: 24)
                Text(shortcut.displayTitle)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(isHovering ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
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
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .help("\(shortcut.displayTitle)\n\(shortcut.urlString)")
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
