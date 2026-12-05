import AppKit
import RackTrayCore
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

public struct SettingsView: View {
    @Bindable var viewModel: HUDViewModel

    @ViewState private var showProxmoxAdvanced = false
    @ViewState private var showARMAdvanced = false
    @ViewState private var showHandBrakeAdvanced = false
    @ViewState private var showBackupAdvanced = false

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                lookAndFeelCard
                modulesSettingsCard
                if viewModel.settings.showProxmoxModule {
                    proxmoxSettingsCard
                }
                if viewModel.settings.showRipperModule || viewModel.settings.showHandBrakeModule {
                    ripperSettingsCard
                }
                if viewModel.settings.showBackupModule {
                    offloadSettingsCard
                }
                notificationsSettingsCard
                generalSettingsCard

                if let banner = viewModel.settingsBannerMessage {
                    HStack(spacing: 6) {
                        Image(systemName: viewModel.settingsBannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(viewModel.settingsBannerIsError ? .red : .green)
                        Text(banner)
                            .font(.system(size: 10.5))
                            .foregroundStyle(viewModel.settingsBannerIsError ? .red : .primary)
                        Spacer()
                    }
                    .padding(8)
                    .background(
                        (viewModel.settingsBannerIsError ? Color.red : Color.green).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                }

                HStack {
                    Button(role: .destructive) {
                        NSApplication.shared.terminate(nil)
                    } label: {
                        Label("Quit RackTray", systemImage: "power")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button {
                        viewModel.saveSettings()
                    } label: {
                        Label("Save Settings", systemImage: "checkmark.shield.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.top, 2)
            }
            .padding(.bottom, 6)
        }
    }

    // MARK: - Look & Feel (Theme, Appearance & Menu Bar Icon)

    private var lookAndFeelCard: some View {
        let palette = viewModel.themePalette
        return GlassCard(tint: palette.cardTint) {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeaderRow(title: "Look & Feel", systemImage: "paintpalette.fill", tint: palette.primary)

                HStack {
                    Text("Appearance")
                        .font(.system(size: 11))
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
                    .frame(width: 190)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("Theme")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], spacing: 6) {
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
                                        .frame(width: 13, height: 13)
                                    Text(preset.displayName)
                                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(
                                    selected ? palette.primary.opacity(0.16) : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(selected ? palette.primary : Color.primary.opacity(0.10), lineWidth: selected ? 1.1 : 0.6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if viewModel.settings.themePreset == .custom {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 14) {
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
                            .font(.system(size: 11, weight: .medium))

                            Text("For per-module color overrides (CPU/RAM rings, card tint, etc.), edit customTheme in config.json.")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("Menu Bar Icon")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 5)], spacing: 5) {
                        ForEach(MenuBarIconOption.allCases) { option in
                            let selected = viewModel.settings.menuBarIcon == option
                            Button {
                                viewModel.settings.menuBarIcon = option
                                viewModel.applyLookAndFeel()
                            } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: option.symbolName)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(option.displayName)
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    selected ? palette.primary.opacity(0.16) : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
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

    // MARK: - Visible Modules

    private var modulesSettingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(title: "Visible Modules", systemImage: "square.grid.2x2", tint: .accentColor)

                Toggle("Proxmox VE Node Status", isOn: $viewModel.settings.showProxmoxModule)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("ARM Disc Ripper", isOn: $viewModel.settings.showRipperModule)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("HandBrake Server", isOn: $viewModel.settings.showHandBrakeModule)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("One-Way Folder Backup (rsync)", isOn: $viewModel.settings.showBackupModule)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
        }
    }

    // MARK: - Proxmox VE Settings

    private var proxmoxSettingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(title: "Proxmox VE", systemImage: "server.rack", tint: .orange)

                endpointRow(
                    title: "Proxmox Host",
                    info: ("Proxmox Host Address", "https://192.168.1.x:8006", "Choose HTTPS or HTTP, enter your Proxmox IP or hostname (LAN or Tailscale), and port 8006."),
                    endpoint: $viewModel.proxmoxEndpoint,
                    includePath: false
                )

                labeledField(
                    "API Token ID",
                    info: ("Proxmox API Token ID", "root@pam!racktray", "Create under Datacenter → Permissions → API Tokens. Assign PVEAuditor on / if Privilege Separation is enabled.")
                ) {
                    TextField("root@pam!racktray", text: $viewModel.settings.proxmoxTokenID)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }

                labeledField(
                    "API Token Secret (Stored in macOS Keychain)",
                    info: ("API Token Secret", "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", "The UUID shown once when creating your token. Saved securely in macOS Keychain—never written to config.json.")
                ) {
                    SecureField("xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", text: $viewModel.proxmoxTokenSecret)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }

                labeledField(
                    "Watched LXC Names (comma-separated)",
                    info: ("Watched LXC Containers", "Jellyfin, Nginx, Portainer", "Case-insensitive partial name matching. Click X/Y running on the HUD to inspect all LXC containers.")
                ) {
                    TextField("Jellyfin, Nginx, Portainer", text: $viewModel.settings.watchedContainersCSV)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                }

                Toggle("Advanced Options", isOn: $showProxmoxAdvanced)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .toggleStyle(.checkbox)

                if showProxmoxAdvanced {
                    VStack(alignment: .leading, spacing: 8) {
                        labeledField(
                            "Node Name (blank = auto-detect)",
                            info: ("Proxmox Node Name", "pve", "The node listed under Datacenter in Proxmox VE. Leave blank to auto-detect your primary online node.")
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
                    .padding(8)
                    .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                HStack {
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
                        .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isTestingProxmox)

                    Spacer()
                }

                if let result = viewModel.proxmoxTestResultMessage {
                    Text(result)
                        .font(.system(size: 10.5))
                        .foregroundStyle(viewModel.proxmoxTestSucceeded ? .green : .red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Disc Ripper & Separate HandBrake Settings

    private var ripperSettingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(
                    title: "ARM Ripper & HandBrake",
                    systemImage: "opticaldisc",
                    tint: .indigo
                )

                Picker("Source", selection: $viewModel.settings.ripperMode) {
                    ForEach(RipperSourceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)

                if viewModel.settings.ripperMode == .httpEndpoint {
                    endpointRow(
                        title: "ARM Server",
                        info: ("ARM JSON Endpoint", "http://192.168.1.x:8080/json?mode=joblist", "Standard Automatic Ripping Machine joblist endpoint (port 8080 by default). Works with LAN or Tailscale addresses."),
                        endpoint: $viewModel.armEndpoint,
                        includePath: false
                    )

                    Toggle("Advanced Options", isOn: $showARMAdvanced)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .toggleStyle(.checkbox)

                    if showARMAdvanced {
                        VStack(alignment: .leading, spacing: 8) {
                            labeledField(
                                "Endpoint Path",
                                info: ("ARM Endpoint Path", "/json?mode=joblist", "Path appended to your ARM server URL. Defaults to /json?mode=joblist.")
                            ) {
                                TextField("/json?mode=joblist", text: $viewModel.armEndpoint.path)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                            }

                            labeledField(
                                "Optional API Key (Keychain)",
                                info: ("ARM API Key", nil, "Leave blank unless ARM sits behind an authenticating proxy. Sent as Authorization: Bearer and X-API-Key.")
                            ) {
                                SecureField("Optional bearer / X-API-Key", text: $viewModel.ripperAPIKey)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                            }

                            Toggle("Allow self-signed TLS for ARM endpoint", isOn: $viewModel.settings.ripperAllowSelfSignedCerts)
                                .font(.system(size: 11))
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                        }
                        .padding(8)
                        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                } else {
                    labeledField(
                        "ARM / HandBrake Log File Path",
                        info: ("ARM Log File", "/Volumes/ARM/logs/arm.log", "Local or SMB-mounted log file. RackTray tails only the last 64 KB.")
                    ) {
                        HStack(spacing: 6) {
                            TextField("/Volumes/ARM/logs/handbrake.log", text: $viewModel.settings.ripperLogPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                            Button("Browse…") {
                                if let path = pickPath(directoriesOnly: false) {
                                    viewModel.settings.ripperLogPath = path
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }

                Divider()
                    .padding(.vertical, 2)

                Toggle("Use separate HandBrake server (e.g. Docker on Proxmox)", isOn: $viewModel.settings.handBrake.enabled)
                    .font(.system(size: 11, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .onChange(of: viewModel.settings.handBrake.enabled) { _, _ in
                        if viewModel.settings.demoModeEnabled {
                            Task { await viewModel.refreshAll() }
                        }
                    }

                if viewModel.settings.handBrake.enabled {
                    separateHandBrakeFields
                }
            }
        }
    }

    private var separateHandBrakeFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("HandBrake Source", selection: $viewModel.settings.handBrake.mode) {
                ForEach(HandBrakeSourceMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            switch viewModel.settings.handBrake.mode {
            case .sshDocker:
                labeledField(
                    "Docker Host SSH",
                    info: ("Docker Host SSH", "root @ 192.168.1.x", "Requires passwordless SSH key login (ssh-copy-id) and Docker socket access. Tailscale MagicDNS hostnames work too.")
                ) {
                    HStack(alignment: .bottom, spacing: 5) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("User")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.tertiary)
                            TextField("root", text: $viewModel.handBrakeSSHEndpoint.user)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 88)
                        }
                        Text("@")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("IP / Hostname")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.tertiary)
                            TextField("192.168.1.x", text: $viewModel.handBrakeSSHEndpoint.host)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                        }
                    }
                }

                labeledField(
                    "Docker Container Name (e.g. jlesage/handbrake)",
                    info: ("Docker Container Name", "handbrake", "Exact container name shown by `docker ps`. Parses jlesage/handbrake logs automatically.")
                ) {
                    TextField("handbrake", text: $viewModel.settings.handBrake.dockerContainerName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }

            case .httpEndpoint:
                endpointRow(
                    title: "HandBrake Status Server",
                    info: ("HandBrake HTTP Endpoint", "http://192.168.1.x:5800/status", "Accepts either JSON status payloads or plain-text HandBrake log output."),
                    endpoint: $viewModel.handBrakeHTTPEndpoint,
                    includePath: false
                )

            case .logFile:
                labeledField("HandBrake Log File Path (local or mounted SMB)") {
                    HStack(spacing: 6) {
                        TextField("/Volumes/Docker/handbrake/log/hb/conversion.log", text: $viewModel.settings.handBrake.logPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                        Button("Browse…") {
                            if let path = pickPath(directoriesOnly: false) {
                                viewModel.settings.handBrake.logPath = path
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            if viewModel.settings.handBrake.mode != .logFile {
                Toggle("Advanced Options", isOn: $showHandBrakeAdvanced)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .toggleStyle(.checkbox)

                if showHandBrakeAdvanced {
                    VStack(alignment: .leading, spacing: 8) {
                        switch viewModel.settings.handBrake.mode {
                        case .sshDocker:
                            HStack(spacing: 8) {
                                labeledField("SSH Port") {
                                    TextField("22", value: $viewModel.settings.handBrake.sshPort, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11, design: .monospaced))
                                        .frame(width: 68)
                                }

                                labeledField(
                                    "SSH Key (optional)",
                                    info: ("SSH Identity Key", "~/.ssh/id_ed25519", "Private key on your Mac for non-interactive SSH (BatchMode=yes).")
                                ) {
                                    TextField("~/.ssh/id_ed25519", text: $viewModel.settings.handBrake.sshIdentityFile)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11, design: .monospaced))
                                }
                            }

                            labeledField(
                                "Remote Log Path (optional — blank reads docker logs)",
                                info: ("Remote Log Path", "/srv/handbrake/config/log/hb/conversion.log", "Leave blank to run `docker logs --tail 250 <container>`. Set a path to tail that file via SSH instead.")
                            ) {
                                TextField("/mnt/appdata/handbrake/log/hb/conversion.log", text: $viewModel.settings.handBrake.remoteLogPath)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                            }

                        case .httpEndpoint:
                            labeledField(
                                "Endpoint Path",
                                info: ("HandBrake Endpoint Path", "/status", "Path appended to your HandBrake HTTP server URL.")
                            ) {
                                TextField("/status", text: $viewModel.handBrakeHTTPEndpoint.path)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                            }

                            labeledField("Optional API Key (Keychain)") {
                                SecureField("Optional bearer / X-API-Key", text: $viewModel.handBrakeAPIKey)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                            }

                            Toggle("Allow self-signed TLS for HandBrake endpoint", isOn: $viewModel.settings.handBrake.allowSelfSignedCerts)
                                .font(.system(size: 11))
                                .toggleStyle(.switch)
                                .controlSize(.mini)

                        case .logFile:
                            EmptyView()
                        }
                    }
                    .padding(8)
                    .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            HStack {
                Button {
                    Task { await viewModel.testHandBrakeConnection() }
                } label: {
                    HStack(spacing: 5) {
                        if viewModel.isTestingHandBrake {
                            ProgressView().controlSize(.mini).scaleEffect(0.75)
                        } else {
                            Image(systemName: "film.stack")
                        }
                        Text("Test HandBrake")
                    }
                    .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isTestingHandBrake)

                Spacer()
            }

            if let hbResult = viewModel.handBrakeTestResultMessage {
                Text(hbResult)
                    .font(.system(size: 10.5))
                    .foregroundStyle(viewModel.handBrakeTestSucceeded ? .green : .red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .background(.indigo.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    // MARK: - One-Way Folder Backup Settings

    private var offloadSettingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(
                    title: "Folder Backup (rsync)",
                    systemImage: "arrow.up.forward.app.fill",
                    tint: .teal,
                    trailingText: "No --delete"
                )

                labeledField(
                    "Local Source Folder",
                    info: ("Source Folder", "~/Documents/Projects", "Contents of this folder are copied one-way with rsync -avh --progress (strictly without --delete).")
                ) {
                    HStack(spacing: 6) {
                        TextField("~/Documents/Projects", text: $viewModel.settings.offload.sourcePath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                        Button("Choose…") {
                            if let path = pickPath(directoriesOnly: true) {
                                viewModel.settings.offload.sourcePath = path
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                Picker("Target Type", selection: $viewModel.settings.offload.targetType) {
                    ForEach(OffloadTargetType.allCases) { target in
                        Text(target.displayName).tag(target)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)

                if viewModel.settings.offload.targetType == .ssh {
                    labeledField(
                        "SSH Host",
                        info: ("SSH Backup Host", "root @ 192.168.1.x", "Requires passwordless SSH key auth to the remote host.")
                    ) {
                        HStack(alignment: .bottom, spacing: 5) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("User")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.tertiary)
                                TextField("root", text: $viewModel.backupSSHEndpoint.user)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 88)
                            }
                            Text("@")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.bottom, 3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("IP / Hostname")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.tertiary)
                                TextField("192.168.1.x", text: $viewModel.backupSSHEndpoint.host)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                            }
                        }
                    }

                    labeledField(
                        "Remote Folder Path",
                        info: ("Remote Backup Path", "/mnt/backups/", "Destination folder on the SSH server where files will be synced one-way.")
                    ) {
                        TextField("/mnt/backups/", text: $viewModel.backupSSHEndpoint.remotePath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }
                } else {
                    labeledField(
                        "Mounted SMB Destination Folder",
                        info: ("Mounted SMB Destination", "/Volumes/Backups/Folder/", "Mount your SMB share in Finder first (⌘K). RackTray checks that /Volumes/<Share> is mounted before syncing.")
                    ) {
                        HStack(spacing: 6) {
                            TextField("/Volumes/Backups/Folder/", text: $viewModel.settings.offload.destinationTarget)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                            Button("Choose…") {
                                if let path = pickPath(directoriesOnly: true) {
                                    viewModel.settings.offload.destinationTarget = path
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }

                Toggle("Advanced Options", isOn: $showBackupAdvanced)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .toggleStyle(.checkbox)

                if showBackupAdvanced {
                    VStack(alignment: .leading, spacing: 8) {
                        if viewModel.settings.offload.targetType == .ssh {
                            HStack(spacing: 8) {
                                labeledField("SSH Port") {
                                    TextField("22", value: $viewModel.settings.offload.sshPort, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11, design: .monospaced))
                                        .frame(width: 68)
                                }

                                labeledField("SSH Key (optional)") {
                                    TextField("~/.ssh/id_ed25519", text: $viewModel.settings.offload.sshIdentityFile)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11, design: .monospaced))
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("COMMAND PREVIEW (STRICT ONE-WAY)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text(viewModel.rsyncCommandPreview)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.teal)
                                .textSelection(.enabled)
                                .padding(6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    .padding(8)
                    .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }

    // MARK: - Notifications Settings

    private var notificationsSettingsCard: some View {
        let palette = viewModel.themePalette
        return GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(title: "Notifications", systemImage: "bell.badge.fill", tint: palette.primary)

                Toggle("Notify on ARM disc rip completion", isOn: $viewModel.settings.notifyOnRipCompletion)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Notify on HandBrake encode completion", isOn: $viewModel.settings.handBrake.notifyOnCompletion)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Toggle("Notify when folder backup completes", isOn: $viewModel.settings.notifyOnOffloadCompletion)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                HStack(spacing: 8) {
                    Button {
                        Task { await viewModel.sendTestNotification() }
                    } label: {
                        Label("Test Notification", systemImage: "bell.badge")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if let feedback = viewModel.notificationTestFeedback {
                        Text(feedback)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - General Settings

    private var generalSettingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(title: "General", systemImage: "slider.horizontal.3", tint: .secondary)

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
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }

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
                    .frame(width: 190)
                }

                Toggle("Demo Mode (preview HUD with sample Proxmox/ZFS/ARM data)", isOn: $viewModel.settings.demoModeEnabled)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .onChange(of: viewModel.settings.demoModeEnabled) { _, _ in
                        Task { await viewModel.refreshAll() }
                    }

                Divider()
                    .opacity(0.4)

                VStack(alignment: .leading, spacing: 6) {
                    Toggle(
                        "Show Desktop Widget",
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
                        HStack {
                            Text("Widget Size")
                                .font(.system(size: 11))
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
                            .frame(width: 190)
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
                        .font(.system(size: 10.5))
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
                        .font(.system(size: 10.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    }
                }

                Divider()
                    .opacity(0.4)

                VStack(alignment: .leading, spacing: 4) {
                    Text("PERSISTENT CONFIG FILE")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text(viewModel.configDisplayPath)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    HStack(spacing: 8) {
                        Button {
                            viewModel.revealConfigInFinder()
                        } label: {
                            Label("Reveal Config", systemImage: "folder")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            viewModel.resetPopoverDimensions()
                        } label: {
                            Label("Auto-Fit", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            viewModel.openSetupWizard()
                        } label: {
                            Label("Setup Wizard…", systemImage: "wand.and.stars")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func endpointRow(
        title: String,
        info: (title: String, example: String?, detail: String),
        endpoint: Binding<EndpointURLParts>,
        includePath: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    FieldInfoButton(title: info.title, example: info.example, detail: info.detail)
                }

                HStack(spacing: 5) {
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
                        .frame(width: 78)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("IP / Hostname")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.tertiary)
                        TextField("192.168.1.x", text: endpoint.host)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Port")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.tertiary)
                        TextField("Port", text: endpoint.port)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 58)
                    }
                }
            }

            if includePath {
                labeledField("Path") {
                    TextField("/json?mode=joblist", text: endpoint.path)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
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
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                if let info {
                    FieldInfoButton(title: info.title, example: info.example, detail: info.detail)
                }
            }
            content()
        }
    }

    private func pickPath(directoriesOnly: Bool) -> String? {
        viewModel.onModalPickerStateChange?(true)
        defer { viewModel.onModalPickerStateChange?(false) }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directoriesOnly
        panel.canChooseFiles = !directoriesOnly
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = directoriesOnly
        panel.prompt = directoriesOnly ? "Select Folder" : "Select Log File"
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
