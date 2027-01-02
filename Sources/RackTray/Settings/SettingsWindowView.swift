import AppKit
import RackTrayCore
import SwiftUI
import UniformTypeIdentifiers

private typealias ViewState<Value> = SwiftUI.State<Value>

public struct SettingsWindowView: View {
    @Bindable var viewModel: HUDViewModel
    @Bindable var navigation: SettingsNavigationState

    @ViewState private var searchText: String = ""
    @ViewState private var showProxmoxAdvanced = false
    @ViewState private var generalSubpage: GeneralSubpage = .root

    private enum GeneralSubpage: Equatable {
        case root
        case startupAndPolling
        case desktopWidget
        case storageAndWizard
    }

    // Inline Shortcut Editor state
    @ViewState private var editingShortcutID: UUID?
    @ViewState private var draftKind: ShortcutKind = .web
    @ViewState private var draftTitle: String = ""
    @ViewState private var draftURL: String = ""
    @ViewState private var draftIconKind: ShortcutIconKind = .favicon
    @ViewState private var draftSymbol: String = "globe"
    @ViewState private var draftCustomImagePath: String = ""
    @ViewState private var draftSMBShares: [ShortcutShareItem] = []
    @ViewState private var editingShareID: UUID?
    @ViewState private var newShareName: String = ""
    @ViewState private var newSharePath: String = ""
    @ViewState private var isAddingNewShortcut: Bool = false

    public init(viewModel: HUDViewModel, navigation: SettingsNavigationState) {
        self.viewModel = viewModel
        self.navigation = navigation
    }

    private var filteredSections: [SettingsSection] {
        SettingsSection.allCases.filter { $0.matches(query: searchText) }
    }

    public var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 214)

            Divider()

            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if filteredSections.isEmpty {
                            emptySearchCard
                        } else {
                            sectionView(for: activeDisplayedSection)
                                .id(activeDisplayedSection)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Color(nsColor: .windowBackgroundColor))
                .onChange(of: navigation.scrollNonce) { _, _ in
                    generalSubpage = .root
                    if let target = navigation.scrollTarget, !searchText.isEmpty && !target.matches(query: searchText) {
                        searchText = ""
                    }
                }
                .onChange(of: searchText) { _, _ in
                    if !filteredSections.isEmpty && !filteredSections.contains(navigation.selectedSection) {
                        navigation.selectedSection = filteredSections[0]
                    }
                }

                Divider()
                bottomActionBar
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            viewModel.preloadShortcutFavicons()
        }
    }

    // MARK: - Left Sidebar

    private var sidebar: some View {
        let palette = viewModel.themePalette
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [palette.primary, palette.secondary],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                    Image(systemName: viewModel.settings.menuBarIcon.symbolName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("RackTray")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    Text("Settings")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)

            // Search Bar
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Search settings…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 0.7)
            )
            .padding(.horizontal, 12)

            // Section Jump List
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(filteredSections) { section in
                        let isSelected = navigation.selectedSection == section
                        Button {
                            navigation.jumpTo(section)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: section.symbolName)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(isSelected ? palette.primary : .secondary)
                                    .frame(width: 18)
                                Text(section.title)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                Spacer()
                                if section == .updates && viewModel.hasAvailableUpdate {
                                    Circle()
                                        .fill(palette.primary)
                                        .frame(width: 7, height: 7)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? palette.primary.opacity(0.15) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
            }

            Spacer(minLength: 0)

            Divider()
                .padding(.horizontal, 12)

            Button(role: .destructive) {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit RackTray", systemImage: "power")
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            .padding(.top, 2)
        }
        .background(
            Color(nsColor: .windowBackgroundColor)
                .overlay(Color(nsColor: .controlBackgroundColor).opacity(0.35))
        )
    }

    private var emptySearchCard: some View {
        SettingsCard {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                Text("No settings match \"\(searchText)\"")
                    .font(.system(size: 13, weight: .semibold))
                Button("Clear Search") {
                    searchText = ""
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }

    // MARK: - Bottom Save Bar

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            if let banner = viewModel.settingsBannerMessage {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.settingsBannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(viewModel.settingsBannerIsError ? .red : .green)
                    Text(banner)
                        .font(.system(size: 11))
                        .foregroundStyle(viewModel.settingsBannerIsError ? .red : .primary)
                        .lineLimit(1)
                }
            } else {
                Text("Preferences save to config.json · Secrets stay in macOS Keychain")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                viewModel.saveSettings()
            } label: {
                Label("Save Settings", systemImage: "checkmark.shield.fill")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(viewModel.themePalette.primary)
            .controlSize(.regular)
            .keyboardShortcut("s", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var activeDisplayedSection: SettingsSection {
        if filteredSections.contains(navigation.selectedSection) {
            return navigation.selectedSection
        }
        return filteredSections.first ?? navigation.selectedSection
    }

    // MARK: - Section Router

    @ViewBuilder
    private func sectionView(for section: SettingsSection) -> some View {
        switch section {
        case .lookAndFeel:
            lookAndFeelCard
        case .shortcuts:
            shortcutsSettingsCard
        case .proxmox:
            proxmoxSettingsCard
        case .media:
            MediaPipelineSettingsView(viewModel: viewModel, resetTrigger: navigation.scrollNonce)
        case .backup:
            BackupProfilesSettingsView(viewModel: viewModel, resetTrigger: navigation.scrollNonce)
        case .notifications:
            notificationsSettingsCard
        case .general:
            generalSettingsCard
        case .updates:
            updatesSettingsCard
        case .about:
            aboutCard
        }
    }

    // MARK: - 1. Look & Feel

    private var lookAndFeelCard: some View {
        let palette = viewModel.themePalette
        return SettingsCard {
            VStack(alignment: .leading, spacing: 11) {
                SectionHeaderRow(title: "Look & Feel", systemImage: "paintpalette.fill", tint: palette.primary)

                HStack {
                    Text("Appearance")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker(
                        "Appearance",
                        selection: Binding(
                            get: { viewModel.settings.appearanceMode },
                            set: { mode in
                                viewModel.settings.appearanceMode = mode
                                viewModel.applyLookAndFeel()
                            }
                        )
                    ) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 210)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Theme")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 6)], spacing: 6) {
                        ForEach(AppThemePreset.allCases) { preset in
                            let selected = viewModel.settings.themePreset == preset
                            Button {
                                viewModel.settings.themePreset = preset
                                viewModel.applyLookAndFeel()
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    Color(hex: preset == .custom ? viewModel.settings.customTheme.primaryHex : preset.defaultPrimaryHex) ?? .orange,
                                                    Color(hex: preset == .custom ? viewModel.settings.customTheme.secondaryHex : preset.defaultSecondaryHex) ?? .indigo
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 14, height: 14)
                                    Text(preset.displayName)
                                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    selected ? palette.primary.opacity(0.16) : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(selected ? palette.primary : Color.primary.opacity(0.10), lineWidth: selected ? 1.1 : 0.6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if viewModel.settings.themePreset == .custom {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 16) {
                                ColorPicker(
                                    "Primary",
                                    selection: Binding(
                                        get: { Color(hex: viewModel.settings.customTheme.primaryHex) ?? .orange },
                                        set: {
                                            viewModel.settings.customTheme.primaryHex = $0.toHexString()
                                            viewModel.applyLookAndFeel()
                                        }
                                    ),
                                    supportsOpacity: false
                                )
                                ColorPicker(
                                    "Secondary",
                                    selection: Binding(
                                        get: { Color(hex: viewModel.settings.customTheme.secondaryHex) ?? .indigo },
                                        set: {
                                            viewModel.settings.customTheme.secondaryHex = $0.toHexString()
                                            viewModel.applyLookAndFeel()
                                        }
                                    ),
                                    supportsOpacity: false
                                )
                            }
                            .font(.system(size: 11.5, weight: .medium))

                            Text("For per-module color overrides (CPU/RAM rings, card tint, etc.), edit customTheme in config.json.")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .padding(9)
                        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Menu Bar Icon")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 6)], spacing: 6) {
                        ForEach(MenuBarIconOption.allCases) { option in
                            let selected = viewModel.settings.menuBarIcon == option
                            Button {
                                viewModel.settings.menuBarIcon = option
                                viewModel.applyLookAndFeel()
                            } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: option.symbolName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(option.displayName)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    selected ? palette.primary.opacity(0.16) : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(selected ? palette.primary : Color.primary.opacity(0.10), lineWidth: selected ? 1.1 : 0.6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. Additional Shortcuts (Up to 10 Browser Links)

    private var shortcutsSettingsCard: some View {
        let palette = viewModel.themePalette
        let count = viewModel.settings.additionalShortcuts.count
        return SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                moduleHeaderRow(
                    title: "Additional Shortcuts",
                    systemImage: "square.grid.3x2.fill",
                    tint: palette.primary,
                    badge: "\(count)/\(AdditionalShortcut.maxCount)",
                    isVisible: Binding(
                        get: { viewModel.settings.enableAdditionalShortcuts },
                        set: { enabled in
                            viewModel.settings.enableAdditionalShortcuts = enabled
                            viewModel.applyLookAndFeel()
                        }
                    )
                )

                if viewModel.settings.enableAdditionalShortcuts {
                    Text("Pin up to \(AdditionalShortcut.maxCount) quick browser links or SMB server shares at the top of your HUD.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)

                    if !viewModel.settings.additionalShortcuts.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(Array(viewModel.settings.additionalShortcuts.enumerated()), id: \.element.id) { index, item in
                                HStack(spacing: 8) {
                                    shortcutThumbnail(for: item)
                                        .frame(width: 26, height: 26)
                                        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 5) {
                                            Text(item.displayTitle)
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .lineLimit(1)
                                            if item.isSMBShortcut {
                                                Text(item.hasShareDropdown ? "SMB · \(item.resolvedSMBShares.count) shares" : "SMB")
                                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                                    .foregroundStyle(palette.primary)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(palette.primary.opacity(0.14), in: Capsule())
                                            }
                                        }
                                        Text(item.urlString)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer()

                                    if index > 0 {
                                        Button {
                                            viewModel.settings.additionalShortcuts.swapAt(index, index - 1)
                                        } label: {
                                            Image(systemName: "chevron.up")
                                                .font(.system(size: 10, weight: .semibold))
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                        .help("Move up")
                                    }

                                    if index < viewModel.settings.additionalShortcuts.count - 1 {
                                        Button {
                                            viewModel.settings.additionalShortcuts.swapAt(index, index + 1)
                                        } label: {
                                            Image(systemName: "chevron.down")
                                                .font(.system(size: 10, weight: .semibold))
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                        .help("Move down")
                                    }

                                    Button("Edit") {
                                        beginEditingShortcut(item)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)

                                    Button(role: .destructive) {
                                        if editingShortcutID == item.id {
                                            cancelShortcutEditor()
                                        }
                                        viewModel.deleteShortcut(id: item.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 10))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .help("Delete shortcut")
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                    }

                    if isAddingNewShortcut || editingShortcutID != nil {
                        shortcutEditorForm
                    } else if count < AdditionalShortcut.maxCount {
                        Button {
                            beginNewShortcut()
                        } label: {
                            Label("Add Shortcut", systemImage: "plus.circle.fill")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    hiddenModuleNote
                }
            }
        }
    }

    private var shortcutEditorForm: some View {
        let palette = viewModel.themePalette
        let previewShortcut = AdditionalShortcut(
            id: editingShortcutID ?? UUID(),
            kind: draftKind,
            title: draftTitle,
            urlString: draftURL,
            iconKind: draftIconKind,
            symbolName: draftSymbol,
            customImagePath: draftCustomImagePath,
            smbShares: draftSMBShares
        )
        let canSave = previewShortcut.resolvedURL != nil
        let availableIconKinds: [ShortcutIconKind] = draftKind == .smb
            ? [.sfSymbol, .customImage]
            : ShortcutIconKind.allCases

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(isAddingNewShortcut ? "NEW SHORTCUT" : "EDIT SHORTCUT")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Shortcut Type", selection: $draftKind) {
                    ForEach(ShortcutKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 250)
                .onChange(of: draftKind) { _, newKind in
                    if newKind == .smb {
                        let trimmed = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty || trimmed == "https://" || trimmed == "http://" {
                            draftURL = "smb://"
                        }
                        if draftIconKind == .favicon {
                            draftIconKind = .sfSymbol
                            if draftSymbol == "globe" {
                                draftSymbol = "externaldrive.connected.to.line.below"
                            }
                        }
                    } else {
                        let trimmed = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty || trimmed == "smb://" {
                            draftURL = "https://"
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                labeledField("Label") {
                    TextField(draftKind == .smb ? "e.g. TrueNAS" : "e.g. Jellyfin", text: $draftTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                }
                .frame(width: 150)

                labeledField(draftKind == .smb ? "SMB Server (one host per shortcut)" : "Browser URL") {
                    TextField(
                        draftKind == .smb ? "smb://192.168.1.x or smb://user@nas.local/Media" : "https://example.com",
                        text: $draftURL
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                }
            }

            if draftKind == .smb {
                smbSharesEditorSection(previewShortcut: previewShortcut, palette: palette)
            }

            HStack {
                Text("Icon Source")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Icon Source", selection: $draftIconKind) {
                    ForEach(availableIconKinds) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: draftKind == .smb ? 190 : 260)
            }

            switch draftIconKind {
            case .favicon:
                Text("RackTray automatically fetches and caches the website's favicon (with icon fallback if offline).")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

            case .sfSymbol:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 5)], spacing: 5) {
                    ForEach(AdditionalShortcut.builtInSymbols, id: \.symbol) { entry in
                        let selected = draftSymbol == entry.symbol
                        Button {
                            draftSymbol = entry.symbol
                        } label: {
                            Image(systemName: entry.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .frame(width: 32, height: 28)
                                .background(
                                    selected ? palette.primary.opacity(0.20) : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(selected ? palette.primary : Color.primary.opacity(0.10), lineWidth: selected ? 1.1 : 0.5)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(entry.label)
                    }
                }

            case .customImage:
                HStack(spacing: 6) {
                    TextField("Select a PNG, JPG, or ICNS image…", text: $draftCustomImagePath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                    Button("Choose Image…") {
                        if let path = pickImageFile() {
                            draftCustomImagePath = path
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 8) {
                Button("Cancel") {
                    cancelShortcutEditor()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(isAddingNewShortcut ? "Add Shortcut" : "Update Shortcut") {
                    commitShortcutDraft()
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)
                .controlSize(.small)
                .disabled(!canSave)

                Spacer()
            }
        }
        .padding(10)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.primary.opacity(0.25), lineWidth: 0.7)
        )
    }

    @ViewBuilder
    private func shortcutThumbnail(for shortcut: AdditionalShortcut) -> some View {
        switch shortcut.iconKind {
        case .customImage:
            if let img = viewModel.customImage(for: shortcut) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .padding(3)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                Image(systemName: shortcut.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(viewModel.themePalette.primary)
            }
        case .favicon:
            if let img = viewModel.faviconImages[shortcut.id] {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .padding(3)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                Image(systemName: shortcut.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(viewModel.themePalette.primary)
            }
        case .sfSymbol:
            Image(systemName: shortcut.symbolName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(viewModel.themePalette.primary)
        }
    }

    private func smbSharesEditorSection(previewShortcut: AdditionalShortcut, palette: RackTrayPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("PREDEFINED SHARES / MOUNT POINTS ON THIS SERVER")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(draftSMBShares.count >= 2 ? "Opens dropdown" : "Mounts directly")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text("Optional: add directories on this single server. 1 share mounts directly on click; 2+ shares open a dropdown menu. Spaces are percent-encoded automatically.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            if !draftSMBShares.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(draftSMBShares.enumerated()), id: \.element.id) { index, share in
                        let isEditingThisShare = editingShareID == share.id
                        HStack(spacing: 6) {
                            Image(systemName: "externaldrive.connected.to.line.below")
                                .font(.system(size: 10))
                                .foregroundStyle(palette.primary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(share.displayName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                if let resolved = previewShortcut.resolvedSMBURL(forSharePath: share.sharePath) {
                                    Text(resolved.absoluteString)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Spacer()
                            if index > 0 {
                                Button {
                                    draftSMBShares.swapAt(index, index - 1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.system(size: 9, weight: .semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .help("Move up")
                            }
                            if index < draftSMBShares.count - 1 {
                                Button {
                                    draftSMBShares.swapAt(index, index + 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9, weight: .semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .help("Move down")
                            }
                            Button("Edit") {
                                editingShareID = share.id
                                newShareName = share.name
                                newSharePath = share.sharePath
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help("Edit share")

                            Button(role: .destructive) {
                                if editingShareID == share.id {
                                    editingShareID = nil
                                    newShareName = ""
                                    newSharePath = ""
                                }
                                draftSMBShares.removeAll { $0.id == share.id }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 9.5))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help("Delete share")
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(
                            isEditingThisShare ? palette.primary.opacity(0.10) : Color.primary.opacity(0.035),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(isEditingThisShare ? palette.primary.opacity(0.45) : Color.clear, lineWidth: 0.8)
                        )
                    }
                }
            }

            HStack(spacing: 6) {
                TextField("Label (optional)", text: $newShareName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .frame(width: 120)

                TextField("Share path (e.g. Backups/MacBook Air)", text: $newSharePath)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))

                if editingShareID != nil {
                    Button("Cancel") {
                        editingShareID = nil
                        newShareName = ""
                        newSharePath = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Update Share") {
                        let cleanPath = newSharePath.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanPath.isEmpty, let targetID = editingShareID else { return }
                        if let idx = draftSMBShares.firstIndex(where: { $0.id == targetID }) {
                            draftSMBShares[idx].name = newShareName.trimmingCharacters(in: .whitespacesAndNewlines)
                            draftSMBShares[idx].sharePath = cleanPath
                        }
                        editingShareID = nil
                        newShareName = ""
                        newSharePath = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.primary)
                    .controlSize(.small)
                    .disabled(newSharePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    Button("Add Share") {
                        let cleanPath = newSharePath.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanPath.isEmpty else { return }
                        draftSMBShares.append(
                            ShortcutShareItem(
                                name: newShareName.trimmingCharacters(in: .whitespacesAndNewlines),
                                sharePath: cleanPath
                            )
                        )
                        newShareName = ""
                        newSharePath = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(newSharePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(8)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func beginNewShortcut() {
        editingShortcutID = nil
        isAddingNewShortcut = true
        draftKind = .web
        draftTitle = ""
        draftURL = "https://"
        draftIconKind = .favicon
        draftSymbol = "globe"
        draftCustomImagePath = ""
        draftSMBShares = []
        editingShareID = nil
        newShareName = ""
        newSharePath = ""
    }

    private func beginEditingShortcut(_ item: AdditionalShortcut) {
        isAddingNewShortcut = false
        editingShortcutID = item.id
        draftKind = item.isSMBShortcut ? .smb : .web
        draftTitle = item.title
        draftURL = item.urlString
        draftIconKind = (draftKind == .smb && item.iconKind == .favicon) ? .sfSymbol : item.iconKind
        draftSymbol = item.symbolName
        draftCustomImagePath = item.customImagePath
        draftSMBShares = item.smbShares
        editingShareID = nil
        newShareName = ""
        newSharePath = ""
    }

    private func cancelShortcutEditor() {
        isAddingNewShortcut = false
        editingShortcutID = nil
        draftSMBShares = []
        editingShareID = nil
        newShareName = ""
        newSharePath = ""
    }

    private func commitShortcutDraft() {
        let cleanURL = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        let finalIconKind: ShortcutIconKind = (draftKind == .smb && draftIconKind == .favicon) ? .sfSymbol : draftIconKind
        let finalShares = draftKind == .smb ? draftSMBShares : []
        let shortcut = AdditionalShortcut(
            id: editingShortcutID ?? UUID(),
            kind: draftKind,
            title: draftTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            urlString: cleanURL,
            iconKind: finalIconKind,
            symbolName: draftSymbol,
            customImagePath: draftCustomImagePath.trimmingCharacters(in: .whitespacesAndNewlines),
            smbShares: finalShares
        )
        if isAddingNewShortcut {
            viewModel.addShortcut(shortcut)
        } else {
            viewModel.updateShortcut(shortcut)
        }
        cancelShortcutEditor()
    }

    // MARK: - 3. Proxmox VE Settings

    private var proxmoxSettingsCard: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                moduleHeaderRow(
                    title: "Proxmox VE",
                    systemImage: "server.rack",
                    tint: viewModel.themePalette.proxmoxAccent,
                    isVisible: $viewModel.settings.showProxmoxModule
                )

                if viewModel.settings.showProxmoxModule {
                    endpointRow(
                        title: "Proxmox Host",
                        info: ("Proxmox Host Address", "https://192.168.1.x:8006", "Choose HTTPS or HTTP, enter your Proxmox IP or hostname (LAN or Tailscale), and port 8006."),
                        endpoint: $viewModel.proxmoxEndpoint
                    )

                    HStack(spacing: 10) {
                        labeledField(
                            "API Token ID",
                            info: ("Proxmox API Token ID", "root@pam!racktray", "Create under Datacenter → Permissions → API Tokens. Assign PVEAuditor on / for read-only monitoring.")
                        ) {
                            TextField("root@pam!racktray", text: $viewModel.settings.proxmoxTokenID)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }

                        labeledField(
                            "API Token Secret (Keychain)",
                            info: ("API Token Secret", "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", "The UUID shown once when creating your token. Saved securely in macOS Keychain—never written to config.json.")
                        ) {
                            SecureField("xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", text: $viewModel.proxmoxTokenSecret)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }
                    }

                    labeledField(
                        "Watched LXC Names (comma-separated)",
                        info: ("Watched LXC Containers", "Jellyfin, Nginx, Portainer", "Case-insensitive partial name matching. Click X/Y running on the HUD to inspect all LXC containers.")
                    ) {
                        TextField("Jellyfin, Nginx, Portainer", text: $viewModel.settings.watchedContainersCSV)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                    }

                    Divider().opacity(0.4)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("OPT-IN POWER ACTIONS")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)

                        Toggle("Enable LXC Container Actions (Start / Stop / Restart · requires VM.PowerMgmt)", isOn: $viewModel.settings.enableProxmoxLXCActions)
                            .font(.system(size: 11))
                            .toggleStyle(.switch)
                            .controlSize(.mini)

                        Toggle("Enable Node Power Actions (Shutdown / Restart with confirmation · requires Sys.PowerMgmt)", isOn: $viewModel.settings.enableProxmoxNodeActions)
                            .font(.system(size: 11))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }

                    Toggle("Advanced Options", isOn: $showProxmoxAdvanced)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .toggleStyle(.checkbox)

                    if showProxmoxAdvanced {
                        VStack(alignment: .leading, spacing: 8) {
                            labeledField(
                                "Default Node Name (blank = auto-detect · multi-node clusters switchable in HUD)",
                                info: ("Proxmox Node Name", "pve", "Leave blank to auto-detect your primary online node. In multi-node clusters you can switch nodes directly from the HUD card header.")
                            ) {
                                TextField("pve", text: $viewModel.settings.proxmoxNodeName)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }

                            Toggle("Allow self-signed TLS certificates (scoped to host)", isOn: $viewModel.settings.allowSelfSignedCerts)
                                .font(.system(size: 11))
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                        }
                        .padding(9)
                        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    HStack(spacing: 10) {
                        Button {
                            Task { await viewModel.testProxmoxConnection() }
                        } label: {
                            HStack(spacing: 5) {
                                if viewModel.isTestingProxmox {
                                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                                } else {
                                    Image(systemName: "bolt.horizontal.circle")
                                }
                                Text("Test Connection")
                            }
                            .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.isTestingProxmox)

                        if let result = viewModel.proxmoxTestResultMessage {
                            Text(result)
                                .font(.system(size: 10.5))
                                .foregroundStyle(viewModel.proxmoxTestSucceeded ? .green : .red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }
                } else {
                    hiddenModuleNote
                }
            }
        }
    }

    // MARK: - 6. Notifications

    private var notificationsSettingsCard: some View {
        let palette = viewModel.themePalette
        let armAllOn = Binding<Bool>(
            get: { viewModel.settings.armInstances.isEmpty ? viewModel.settings.notifyOnRipCompletion : viewModel.settings.armInstances.allSatisfy(\.notifyOnCompletion) },
            set: { val in
                viewModel.settings.notifyOnRipCompletion = val
                for i in viewModel.settings.armInstances.indices {
                    viewModel.settings.armInstances[i].notifyOnCompletion = val
                }
            }
        )
        let engramCompleteAllOn = Binding<Bool>(
            get: { viewModel.settings.engramInstances.isEmpty ? true : viewModel.settings.engramInstances.allSatisfy(\.notifyOnCompletion) },
            set: { val in
                for i in viewModel.settings.engramInstances.indices {
                    viewModel.settings.engramInstances[i].notifyOnCompletion = val
                }
            }
        )
        let engramReviewAllOn = Binding<Bool>(
            get: { viewModel.settings.engramInstances.isEmpty ? true : viewModel.settings.engramInstances.allSatisfy(\.notifyOnReviewNeeded) },
            set: { val in
                for i in viewModel.settings.engramInstances.indices {
                    viewModel.settings.engramInstances[i].notifyOnReviewNeeded = val
                }
            }
        )
        let hbAllOn = Binding<Bool>(
            get: { viewModel.settings.handBrakeInstances.isEmpty ? viewModel.settings.handBrake.notifyOnCompletion : viewModel.settings.handBrakeInstances.allSatisfy(\.notifyOnCompletion) },
            set: { val in
                viewModel.settings.handBrake.notifyOnCompletion = val
                for i in viewModel.settings.handBrakeInstances.indices {
                    viewModel.settings.handBrakeInstances[i].notifyOnCompletion = val
                }
            }
        )
        let backupAllOn = Binding<Bool>(
            get: { viewModel.settings.backupProfiles.isEmpty ? viewModel.settings.notifyOnOffloadCompletion : viewModel.settings.backupProfiles.allSatisfy(\.notifyOnCompletion) },
            set: { val in
                viewModel.settings.notifyOnOffloadCompletion = val
                for i in viewModel.settings.backupProfiles.indices {
                    viewModel.settings.backupProfiles[i].notifyOnCompletion = val
                }
            }
        )
        let catchUpAllOn = Binding<Bool>(
            get: { viewModel.settings.backupProfiles.isEmpty ? viewModel.settings.notifyOnMissedBackupCatchUp : viewModel.settings.backupProfiles.allSatisfy(\.notifyOnMissedCatchUp) },
            set: { val in
                viewModel.settings.notifyOnMissedBackupCatchUp = val
                for i in viewModel.settings.backupProfiles.indices {
                    viewModel.settings.backupProfiles[i].notifyOnMissedCatchUp = val
                }
            }
        )

        return SettingsCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(title: "Notifications", systemImage: "bell.badge.fill", tint: palette.primary)

                Text("Quick toggles apply across all configured instances/profiles. You can also customize alerts per instance in Media Pipeline or Folder Backup.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                Toggle("Notify on ARM disc rip completion", isOn: armAllOn)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Notify when Engram job needs Human Review (Review Needed)", isOn: engramReviewAllOn)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Notify on Engram job completion", isOn: engramCompleteAllOn)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Notify on HandBrake encode completion", isOn: hbAllOn)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Notify when folder backup completes", isOn: backupAllOn)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Notify when catching up on a missed scheduled backup", isOn: catchUpAllOn)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                HStack(spacing: 8) {
                    Button {
                        Task { await viewModel.sendTestNotification() }
                    } label: {
                        Label("Test Notification", systemImage: "bell.badge")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if let feedback = viewModel.notificationTestFeedback {
                        Text(feedback)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - 7. General (macOS General-Style Drill-Down)

    @ViewBuilder
    private var generalSettingsCard: some View {
        switch generalSubpage {
        case .root:
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("General")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("Startup behavior, polling cadence, Desktop Glass Widget, and persistent config storage.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                SettingsGroupedContainer {
                    SettingsDrillRow(
                        title: "Startup & Polling",
                        subtitle: "Login item · Poll every \(Int(viewModel.settings.pollIntervalSeconds))s\(viewModel.settings.demoModeEnabled ? " · Demo Mode ON" : "")",
                        systemImage: "arrow.triangle.2.circlepath",
                        iconColor: .blue,
                        trailingStatus: viewModel.startAtLogin ? "At Login" : nil
                    ) {
                        withAnimation(.snappy(duration: 0.2)) { generalSubpage = .startupAndPolling }
                    }

                    Divider().padding(.leading, 46)

                    SettingsDrillRow(
                        title: "Desktop Glass Widget",
                        subtitle: viewModel.settings.desktopWidget.enabled
                            ? "\(viewModel.settings.desktopWidget.size.displayName) · \(viewModel.settings.desktopWidget.floatOnTop ? "Floating" : "Pinned to desktop")"
                            : "Disabled",
                        systemImage: "rectangle.inset.filled.and.person.filled",
                        iconColor: viewModel.themePalette.engramAccent,
                        trailingStatus: viewModel.settings.desktopWidget.enabled ? "On" : "Off",
                        trailingStatusColor: viewModel.settings.desktopWidget.enabled ? .green : .secondary
                    ) {
                        withAnimation(.snappy(duration: 0.2)) { generalSubpage = .desktopWidget }
                    }

                    Divider().padding(.leading, 46)

                    SettingsDrillRow(
                        title: "Storage, Layout & Setup Wizard",
                        subtitle: viewModel.configDisplayPath,
                        systemImage: "folder.badge.gearshape",
                        iconColor: .gray
                    ) {
                        withAnimation(.snappy(duration: 0.2)) { generalSubpage = .storageAndWizard }
                    }
                }
            }

        case .startupAndPolling:
            VStack(alignment: .leading, spacing: 12) {
                SettingsDrillBackBar(
                    backTitle: "General",
                    currentTitle: "Startup & Polling",
                    onBack: { withAnimation(.snappy(duration: 0.2)) { generalSubpage = .root } }
                )

                SettingsCard {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Toggle(
                                "Start RackTray at Login",
                                isOn: Binding(
                                    get: { viewModel.startAtLogin },
                                    set: { viewModel.setStartAtLogin($0) }
                                )
                            )
                            .font(.system(size: 11.5))
                            .toggleStyle(.checkbox)
                            .disabled(!viewModel.isLoginItemAvailable)

                            if let note = viewModel.loginItemFeedback {
                                Text(note)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Divider().opacity(0.4)

                        HStack {
                            Text("Poll Interval")
                                .font(.system(size: 11.5))
                            Spacer()
                            Picker("Poll Interval", selection: $viewModel.settings.pollIntervalSeconds) {
                                Text("5s").tag(5.0)
                                Text("10s").tag(10.0)
                                Text("30s").tag(30.0)
                                Text("60s").tag(60.0)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.small)
                            .frame(width: 210)
                        }

                        Divider().opacity(0.4)

                        Toggle("Demo Mode (preview HUD with sample Proxmox/ZFS/ARM/Engram data)", isOn: $viewModel.settings.demoModeEnabled)
                            .font(.system(size: 11.5))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .onChange(of: viewModel.settings.demoModeEnabled) { _, _ in
                                Task { await viewModel.refreshAll() }
                            }
                    }
                }
            }

        case .desktopWidget:
            VStack(alignment: .leading, spacing: 12) {
                SettingsDrillBackBar(
                    backTitle: "General",
                    currentTitle: "Desktop Glass Widget",
                    onBack: { withAnimation(.snappy(duration: 0.2)) { generalSubpage = .root } }
                )

                SettingsCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(
                            "Show Desktop Glass Widget",
                            isOn: Binding(
                                get: { viewModel.settings.desktopWidget.enabled },
                                set: { enabled in
                                    var next = viewModel.settings.desktopWidget
                                    next.enabled = enabled
                                    viewModel.updateDesktopWidget(next)
                                }
                            )
                        )
                        .font(.system(size: 11.5, weight: .medium))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                        if viewModel.settings.desktopWidget.enabled {
                            Divider().opacity(0.4)

                            HStack {
                                Text("Widget Size")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Picker(
                                    "Widget Size",
                                    selection: Binding(
                                        get: { viewModel.settings.desktopWidget.size },
                                        set: { size in
                                            var next = viewModel.settings.desktopWidget
                                            next.size = size
                                            viewModel.updateDesktopWidget(next)
                                        }
                                    )
                                ) {
                                    ForEach(DesktopWidgetSize.allCases) { size in
                                        Text(size.displayName).tag(size)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                .controlSize(.small)
                                .frame(width: 210)
                            }

                            Toggle(
                                "Float above other windows (off = pinned to desktop)",
                                isOn: Binding(
                                    get: { viewModel.settings.desktopWidget.floatOnTop },
                                    set: { float in
                                        var next = viewModel.settings.desktopWidget
                                        next.floatOnTop = float
                                        viewModel.updateDesktopWidget(next)
                                    }
                                )
                            )
                            .font(.system(size: 11.5))
                            .toggleStyle(.switch)
                            .controlSize(.mini)

                            Toggle(
                                "Lock widget position",
                                isOn: Binding(
                                    get: { viewModel.settings.desktopWidget.locked },
                                    set: { locked in
                                        var next = viewModel.settings.desktopWidget
                                        next.locked = locked
                                        viewModel.updateDesktopWidget(next)
                                    }
                                )
                            )
                            .font(.system(size: 11.5))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                        }
                    }
                }
            }

        case .storageAndWizard:
            VStack(alignment: .leading, spacing: 12) {
                SettingsDrillBackBar(
                    backTitle: "General",
                    currentTitle: "Storage, Layout & Setup Wizard",
                    onBack: { withAnimation(.snappy(duration: 0.2)) { generalSubpage = .root } }
                )

                SettingsCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PERSISTENT CONFIG FILE")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text(viewModel.configDisplayPath)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        HStack(spacing: 8) {
                            Button {
                                viewModel.revealConfigInFinder()
                            } label: {
                                Label("Reveal Config", systemImage: "folder")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                viewModel.resetPopoverDimensions()
                            } label: {
                                Label("Auto-Fit HUD", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                viewModel.openSetupWizard()
                            } label: {
                                Label("Setup Wizard…", systemImage: "wand.and.stars")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 8. Automatic App Updates

    private var updatesSettingsCard: some View {
        let palette = viewModel.themePalette
        return SettingsCard {
            VStack(alignment: .leading, spacing: 11) {
                SectionHeaderRow(title: "Updates", systemImage: "arrow.down.circle.fill", tint: palette.primary)

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text("Installed Version")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("v\(viewModel.currentAppVersionString)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(.primary.opacity(0.08), in: Capsule())
                        }
                        updateStatusSubtitle
                    }

                    Spacer()

                    Button {
                        Task { await viewModel.checkForUpdates(userInitiated: true) }
                    } label: {
                        if case .checking = viewModel.updateState {
                            HStack(spacing: 5) {
                                ProgressView()
                                    .controlSize(.mini)
                                    .scaleEffect(0.75)
                                Text("Checking…")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                        } else {
                            Label("Check for Updates", systemImage: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.updateState.isBusy)
                }

                updateStateDetailPanel

                Divider().opacity(0.4)

                VStack(alignment: .leading, spacing: 8) {
                    Toggle(
                        "Check for updates on start",
                        isOn: Binding(
                            get: { viewModel.settings.checkForUpdatesOnStart },
                            set: { enabled in
                                viewModel.settings.checkForUpdatesOnStart = enabled
                                viewModel.saveUpdatePreferences()
                            }
                        )
                    )
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                    VStack(alignment: .leading, spacing: 2) {
                        Toggle(
                            "Automatically download and install updates",
                            isOn: Binding(
                                get: { viewModel.settings.automaticallyInstallUpdates },
                                set: { enabled in
                                    viewModel.settings.automaticallyInstallUpdates = enabled
                                    viewModel.saveUpdatePreferences()
                                }
                            )
                        )
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                        Text("Downloads the official GitHub release DMG, verifies its SHA-256 checksum, replaces RackTray.app, and relaunches automatically.")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusSubtitle: some View {
        switch viewModel.updateState {
        case .idle:
            if let checkedAt = viewModel.lastUpdateCheckAt {
                HStack(spacing: 4) {
                    Text("Last checked")
                    Text(checkedAt, style: .time)
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            } else {
                Text("Checks official RackTray releases on GitHub.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        case .checking:
            Text("Contacting GitHub Releases…")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        case .upToDate(let checkedAt):
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.green)
                Text("You're up to date · Checked")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(checkedAt, style: .time)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        case .updateAvailable(let release):
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10))
                    .foregroundStyle(viewModel.themePalette.primary)
                Text("Update available: v\(release.version.description)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(viewModel.themePalette.primary)
            }
        case .downloading(_, _, let status):
            Text(status)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        case .installing(_, let status):
            Text(status)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        case .failed:
            Text("Update check or installation encountered an error.")
                .font(.system(size: 10))
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private var updateStateDetailPanel: some View {
        let palette = viewModel.themePalette
        switch viewModel.updateState {
        case .idle, .checking, .upToDate:
            EmptyView()

        case .updateAvailable(let release):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(release.title)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            Text("v\(viewModel.currentAppVersionString) → v\(release.version.description)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.primary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.primary.opacity(0.14), in: Capsule())
                        }
                        if let published = release.publishedAt {
                            HStack(spacing: 4) {
                                Text("Released")
                                Text(published, style: .date)
                            }
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button {
                        viewModel.installUpdate(release)
                    } label: {
                        Label("Install", systemImage: "arrow.down.to.line")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.primary)
                    .controlSize(.small)
                    .disabled(!viewModel.isRunningFromAppBundle)
                }

                if !release.releaseNotes.isEmpty {
                    ScrollView {
                        Text(release.releaseNotes)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 110)
                    .padding(8)
                    .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                HStack(spacing: 8) {
                    if !viewModel.isRunningFromAppBundle {
                        Text("Run from RackTray.app to install directly.")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                    } else if release.sha256DownloadURL != nil {
                        Label("SHA-256 verified", systemImage: "checkmark.shield")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("View Release Notes") {
                        viewModel.openURLInBrowser(release.htmlURL)
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.primary)
                }
            }
            .padding(10)
            .background(palette.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(palette.primary.opacity(0.25), lineWidth: 0.75)
            )

        case .downloading(let release, let progress, let status):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Updating to v\(release.version.description)")
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    if let progress {
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.primary)
                    }
                }
                if let progress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(palette.primary)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(palette.primary)
                }
                Text(status)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

        case .installing(let release, let status):
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Installing RackTray v\(release.version.description)…")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(status)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(10)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

        case .failed(let message, let release):
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                    Text(message)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }

                if let release {
                    HStack(spacing: 8) {
                        Button("Retry Install") {
                            viewModel.installUpdate(release)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!viewModel.isRunningFromAppBundle)

                        Button("Download Manually") {
                            viewModel.openURLInBrowser(release.htmlURL)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()
                    }
                }
            }
            .padding(9)
            .background(.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    // MARK: - 9. About RackTray

    private var aboutCard: some View {
        let palette = viewModel.themePalette
        let version = viewModel.currentAppVersionString
        return SettingsCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeaderRow(title: "About RackTray", systemImage: "info.circle.fill", tint: palette.primary)

                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [palette.primary, palette.secondary],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 56, height: 56)
                            .shadow(color: palette.primary.opacity(0.32), radius: 10, y: 4)
                        Image(systemName: viewModel.settings.menuBarIcon.symbolName)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text("RackTray")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                            Text("v\(version)")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(.primary.opacity(0.08), in: Capsule())
                        }
                        Text("Native macOS menu bar HUD & desktop widget for Proxmox VE, ARM disc ripping, HandBrake encoding, and safe one-way folder backups.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        if let url = URL(string: "https://github.com/LoganTCP/RackTray") {
                            viewModel.openURLInBrowser(url)
                        }
                    } label: {
                        Label("GitHub Repository", systemImage: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        if let url = URL(string: "https://github.com/LoganTCP/RackTray/wiki") {
                            viewModel.openURLInBrowser(url)
                        }
                    } label: {
                        Label("Documentation Wiki", systemImage: "book.closed")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        if let url = URL(string: "https://github.com/LoganTCP/RackTray/releases") {
                            viewModel.openURLInBrowser(url)
                        }
                    } label: {
                        Label("Releases", systemImage: "shippingbox")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Divider().opacity(0.4)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Copyright © 2026 Logan Eller · Released under the MIT License.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text("Built with Swift 6 & SwiftUI · Zero third-party dependencies · Credentials stored exclusively in macOS Keychain.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Form Helpers

    private func moduleHeaderRow(
        title: String,
        systemImage: String,
        tint: Color,
        badge: String? = nil,
        isVisible: Binding<Bool>
    ) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary)
            if let badge, !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.primary.opacity(0.06), in: Capsule())
            }
            Spacer()
            Text(isVisible.wrappedValue ? "Shown" : "Hidden")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Toggle("", isOn: isVisible)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    private var hiddenModuleNote: some View {
        Text("Hidden from HUD — switch on above to show and configure.")
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
    }

    private func endpointRow(
        title: String,
        info: (title: String, example: String?, detail: String),
        endpoint: Binding<EndpointURLParts>
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                FieldInfoButton(title: info.title, example: info.example, detail: info.detail)
            }

            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Protocol")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Picker("Protocol", selection: endpoint.scheme) {
                        ForEach(URLSchemeOption.allCases) { scheme in
                            Text(scheme.displayName).tag(scheme)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 82)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("IP / Hostname")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.tertiary)
                    TextField("192.168.1.x", text: endpoint.host)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Port")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.tertiary)
                    TextField("Port", text: endpoint.port)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(width: 68)
                }
            }
        }
    }

    private func labeledField<Content: View>(
        _ title: String,
        info: (title: String, example: String?, detail: String)? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if let info {
                    FieldInfoButton(title: info.title, example: info.example, detail: info.detail)
                }
            }
            content()
        }
    }

    private func pickFileOrDirectory(initialDirectory: String) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = "Exclude"
        let trimmed = initialDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let expanded = NSString(string: trimmed).expandingTildeInPath
            if FileManager.default.fileExists(atPath: expanded) {
                panel.directoryURL = URL(fileURLWithPath: expanded)
            }
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func pickPath(directoriesOnly: Bool) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directoriesOnly
        panel.canChooseFiles = !directoriesOnly
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = directoriesOnly
        panel.prompt = directoriesOnly ? "Select Folder" : "Select Log File"
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func pickImageFile() -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Select Icon Image"
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

/// Native macOS grouped Settings card (avoids `.glassEffect` inside standard opaque ScrollViews,
/// which blanks scrolling subviews on macOS 26/27 Tahoe).
private struct SettingsCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay(
                shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.75)
            )
    }
}
