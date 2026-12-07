import AppKit
import RackTrayCore
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

private enum WizardStep: Int, CaseIterable {
    case welcome = 0
    case lookAndFeel
    case proxmox
    case armRipper
    case handBrake
    case folderBackup
    case complete

    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .lookAndFeel: return "Look & Feel"
        case .proxmox: return "Proxmox VE"
        case .armRipper: return "ARM Ripper"
        case .handBrake: return "HandBrake Server"
        case .folderBackup: return "Folder Backup"
        case .complete: return "All Set"
        }
    }
}

public struct SetupWizardView: View {
    @Bindable var viewModel: HUDViewModel
    let onDismiss: (_ openPopover: Bool) -> Void

    @ViewState private var step: WizardStep = .welcome
    @ViewState private var skippedModules: Set<String> = []
    @ViewState private var showProxmoxAdvanced = false
    @ViewState private var showARMAdvanced = false
    @ViewState private var showHandBrakeAdvanced = false
    @ViewState private var showBackupAdvanced = false
    @ViewState private var validationError: String?

    public init(viewModel: HUDViewModel, onDismiss: @escaping (_ openPopover: Bool) -> Void) {
        self.viewModel = viewModel
        self.onDismiss = onDismiss
    }

    private var palette: RackTrayPalette {
        viewModel.themePalette
    }

    public var body: some View {
        ZStack {
            AmbientBlobsBackground(primary: palette.primary, secondary: palette.secondary)

            VStack(spacing: 0) {
                stepIndicatorHeader
                    .padding(.top, 18)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)

                Group {
                    switch step {
                    case .welcome:
                        welcomeStep
                    case .lookAndFeel:
                        lookAndFeelStep
                    case .proxmox:
                        proxmoxStep
                    case .armRipper:
                        armStep
                    case .handBrake:
                        handBrakeStep
                    case .folderBackup:
                        backupStep
                    case .complete:
                        completeStep
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 28)

                if let error = activeValidationError {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.orange.opacity(0.45), lineWidth: 0.8)
                    )
                    .padding(.horizontal, 28)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                footerBar
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
            }
        }
        .frame(width: 580, height: 540)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .preferredColorScheme(.dark)
    }

    // MARK: - Step Indicator Header

    private var stepIndicatorHeader: some View {
        HStack(spacing: 8) {
            ForEach(WizardStep.allCases, id: \.rawValue) { item in
                let isCurrent = item == step
                let isPast = item.rawValue < step.rawValue
                Capsule()
                    .fill(
                        isCurrent
                            ? AnyShapeStyle(LinearGradient(colors: [palette.primary, palette.secondary], startPoint: .leading, endPoint: .trailing))
                            : AnyShapeStyle(Color.white.opacity(isPast ? 0.55 : 0.16))
                    )
                    .frame(width: isCurrent ? 28 : 10, height: 5)
                    .animation(.spring(duration: 0.35), value: step)
            }
            Spacer()
            Text("Step \(step.rawValue + 1) of \(WizardStep.allCases.count)")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))

            // Widget-style circular close button in top-right (replaces macOS traffic lights)
            Button {
                onDismiss(false)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .focusEffectDisabled()
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
            .help("Close Setup Wizard")
            .padding(.leading, 4)
        }
    }

    // MARK: - Step 1: Welcome

    private var welcomeStep: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 8)

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.primary.opacity(0.45), palette.secondary.opacity(0.0)],
                            center: .center,
                            startRadius: 8,
                            endRadius: 68
                        )
                    )
                    .frame(width: 128, height: 128)

                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [palette.primary, palette.secondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 84, height: 84)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(.white.opacity(0.32), lineWidth: 1.2)
                    )
                    .shadow(color: palette.primary.opacity(0.38), radius: 18, y: 6)

                Image(systemName: viewModel.settings.menuBarIcon.symbolName)
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 8) {
                Text("Welcome to RackTray")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text("Your native macOS menu bar HUD for Proxmox VE, ARM disc ripping, HandBrake encoding, and safe one-way folder backups.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }

            HStack(spacing: 10) {
                welcomeFeatureChip(icon: "server.rack", title: "Proxmox VE", tint: palette.proxmoxAccent)
                welcomeFeatureChip(icon: "opticaldisc", title: "ARM Ripper", tint: palette.armAccent)
                welcomeFeatureChip(icon: "film.stack", title: "HandBrake", tint: palette.handBrakeAccent)
                welcomeFeatureChip(icon: "arrow.up.forward.app.fill", title: "Backup", tint: palette.backupAccent)
            }
            .padding(.top, 4)

            Text("Only use some of these? Click Skip on any module to hide it automatically.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.55))

            Spacer(minLength: 8)
        }
    }

    private func welcomeFeatureChip(icon: String, title: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.7))
    }

    // MARK: - Step 2: Look & Feel

    private var lookAndFeelStep: some View {
        wizardCard(
            icon: "paintpalette.fill",
            tint: palette.primary,
            title: "Choose Your Look & Feel",
            subtitle: "Pick a color theme and menu bar icon—you can customize them anytime in Settings."
        ) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("THEME")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 8)], spacing: 8) {
                        ForEach(AppThemePreset.allCases) { preset in
                            let selected = viewModel.settings.themePreset == preset
                            Button {
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    viewModel.settings.themePreset = preset
                                }
                            } label: {
                                HStack(spacing: 7) {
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
                                        .frame(width: 16, height: 16)
                                    Text(preset.displayName)
                                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(.white.opacity(selected ? 0.18 : 0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(selected ? palette.primary : .white.opacity(0.12), lineWidth: selected ? 1.4 : 0.7)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if viewModel.settings.themePreset == .custom {
                        HStack(spacing: 16) {
                            ColorPicker(
                                "Primary",
                                selection: Binding(
                                    get: { Color(hex: viewModel.settings.customTheme.primaryHex) ?? .orange },
                                    set: { viewModel.settings.customTheme.primaryHex = $0.toHexString() }
                                ),
                                supportsOpacity: false
                            )
                            ColorPicker(
                                "Secondary",
                                selection: Binding(
                                    get: { Color(hex: viewModel.settings.customTheme.secondaryHex) ?? .indigo },
                                    set: { viewModel.settings.customTheme.secondaryHex = $0.toHexString() }
                                ),
                                supportsOpacity: false
                            )
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.top, 4)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("MENU BAR ICON")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                        ForEach(MenuBarIconOption.allCases) { option in
                            let selected = viewModel.settings.menuBarIcon == option
                            Button {
                                viewModel.settings.menuBarIcon = option
                                viewModel.applyLookAndFeel()
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: option.symbolName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text(option.displayName)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.8))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(.white.opacity(selected ? 0.20 : 0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(selected ? palette.primary : .white.opacity(0.12), lineWidth: selected ? 1.4 : 0.7)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Step 3: Proxmox VE

    private var proxmoxStep: some View {
        wizardCard(
            icon: "server.rack",
            tint: palette.proxmoxAccent,
            title: "Connect Proxmox VE",
            subtitle: "Monitor node CPU/RAM, LXC containers, and ZFS pool health. Secrets stay in macOS Keychain."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                wizardEndpointRow(
                    title: "Proxmox Host",
                    info: ("Proxmox Host Address", "https://192.168.1.x:8006", "Choose HTTPS or HTTP, enter your Proxmox IP or hostname (LAN or Tailscale), and port 8006."),
                    endpoint: $viewModel.proxmoxEndpoint,
                    includePath: false,
                    required: true
                )

                HStack(spacing: 10) {
                    wizardField(
                        "API Token ID",
                        info: ("Proxmox API Token ID", "root@pam!racktray", "Create under Datacenter → Permissions → API Tokens. Assign PVEAuditor on / if Privilege Separation is enabled."),
                        required: true
                    ) {
                        TextField("root@pam!racktray", text: $viewModel.settings.proxmoxTokenID)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    wizardField(
                        "API Token Secret",
                        info: ("API Token Secret", "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", "The UUID shown once when creating the token. Stored exclusively in macOS Keychain—never written to config.json."),
                        required: true
                    ) {
                        SecureField("xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", text: $viewModel.proxmoxTokenSecret)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                }

                wizardField(
                    "Watched LXC Names (comma-separated)",
                    info: ("Watched LXC Containers", "Jellyfin, Nginx, Portainer", "Matches container names case-insensitively (substring match). Click X/Y running on the HUD to inspect all LXCs.")
                ) {
                    TextField("Jellyfin, Nginx, Portainer", text: $viewModel.settings.watchedContainersCSV)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                }

                Toggle("Advanced Options", isOn: $showProxmoxAdvanced)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .toggleStyle(.checkbox)

                if showProxmoxAdvanced {
                    VStack(alignment: .leading, spacing: 10) {
                        wizardField(
                            "Node Name (optional)",
                            info: ("Proxmox Node Name", "pve", "The node name under Datacenter in Proxmox VE. Leave blank to auto-detect your primary online node.")
                        ) {
                            TextField("pve", text: $viewModel.settings.proxmoxNodeName)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }

                        Toggle("Allow self-signed TLS certificates (scoped to this host)", isOn: $viewModel.settings.allowSelfSignedCerts)
                            .font(.system(size: 11.5))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }
                    .padding(10)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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

                    if let msg = viewModel.proxmoxTestResultMessage {
                        Text(msg)
                            .font(.system(size: 10.5))
                            .foregroundStyle(viewModel.proxmoxTestSucceeded ? .green : .red)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    // MARK: - Step 4: ARM Ripper

    private var armStep: some View {
        wizardCard(
            icon: "opticaldisc",
            tint: palette.armAccent,
            title: "ARM Disc Ripper",
            subtitle: "Track live disc rips from Automatic Ripping Machine and receive macOS alerts when done."
        ) {
            VStack(alignment: .leading, spacing: 11) {
                Picker("Source", selection: $viewModel.settings.ripperMode) {
                    ForEach(RipperSourceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)

                if viewModel.settings.ripperMode == .httpEndpoint {
                    wizardEndpointRow(
                        title: "ARM Server",
                        info: ("ARM JSON Endpoint", "http://192.168.1.x:8080/json?mode=joblist", "Standard Automatic Ripping Machine joblist endpoint (port 8080 by default). Works with LAN IPs or Tailscale addresses."),
                        endpoint: $viewModel.armEndpoint,
                        includePath: false,
                        required: true
                    )
                } else {
                    wizardField(
                        "ARM / HandBrake Log File Path",
                        info: ("ARM Log File", "/Volumes/ARM/logs/arm.log", "Path to a local or mounted SMB log file. RackTray tails only the last 64 KB for low overhead."),
                        required: true
                    ) {
                        HStack(spacing: 6) {
                            TextField("/Volumes/ARM/logs/arm.log", text: $viewModel.settings.ripperLogPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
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

                Toggle("Notify when a disc rip completes", isOn: $viewModel.settings.notifyOnRipCompletion)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                if viewModel.settings.ripperMode == .httpEndpoint {
                    Toggle("Advanced Options", isOn: $showARMAdvanced)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .toggleStyle(.checkbox)

                    if showARMAdvanced {
                        VStack(alignment: .leading, spacing: 10) {
                            wizardField(
                                "Endpoint Path",
                                info: ("ARM Endpoint Path", "/json?mode=joblist", "Path appended to your ARM server URL. Defaults to /json?mode=joblist.")
                            ) {
                                TextField("/json?mode=joblist", text: $viewModel.armEndpoint.path)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }

                            wizardField(
                                "Optional API Key (Keychain)",
                                info: ("ARM API Key", nil, "Leave blank unless your ARM web UI is behind an authenticating reverse proxy. Sent as Bearer & X-API-Key.")
                            ) {
                                SecureField("Optional bearer / X-API-Key", text: $viewModel.ripperAPIKey)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }

                            Toggle("Allow self-signed TLS for ARM endpoint", isOn: $viewModel.settings.ripperAllowSelfSignedCerts)
                                .font(.system(size: 11.5))
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                        }
                        .padding(10)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await viewModel.testARMConnection() }
                    } label: {
                        HStack(spacing: 5) {
                            if viewModel.isTestingARM {
                                ProgressView().controlSize(.mini).scaleEffect(0.75)
                            } else {
                                Image(systemName: "opticaldisc")
                            }
                            Text("Test ARM")
                        }
                        .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isTestingARM)

                    if let msg = viewModel.armTestResultMessage {
                        Text(msg)
                            .font(.system(size: 10.5))
                            .foregroundStyle(viewModel.armTestSucceeded ? .green : .red)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    // MARK: - Step 5: Separate HandBrake Server

    private var handBrakeStep: some View {
        wizardCard(
            icon: "film.stack",
            tint: palette.handBrakeAccent,
            title: "Separate HandBrake Server",
            subtitle: "Have HandBrake running on its own server or Proxmox Docker container? Connect it here—or skip if it shares your ARM host."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Enable separate HandBrake server", isOn: $viewModel.settings.handBrake.enabled)
                    .font(.system(size: 12, weight: .semibold))
                    .toggleStyle(.switch)
                    .controlSize(.small)

                if viewModel.settings.handBrake.enabled {
                    Picker("HandBrake Source", selection: $viewModel.settings.handBrake.mode) {
                        ForEach(HandBrakeSourceMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)

                    switch viewModel.settings.handBrake.mode {
                    case .sshDocker:
                        wizardField(
                            "Docker Host SSH",
                            info: ("SSH Docker Host", "root @ 192.168.1.x", "Requires passwordless SSH key login (ssh-copy-id) and Docker access on the host. Tailscale hostnames work too."),
                            required: true
                        ) {
                            HStack(alignment: .bottom, spacing: 6) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("User")
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.55))
                                    TextField("root", text: $viewModel.handBrakeSSHEndpoint.user)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .frame(width: 105)
                                }
                                Text("@")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .padding(.bottom, 3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("IP / Hostname")
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.55))
                                    TextField("192.168.1.x", text: $viewModel.handBrakeSSHEndpoint.host)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                            }
                        }

                        wizardField(
                            "Container Name",
                            info: ("Docker Container Name", "handbrake", "Exact container name from `docker ps` (supports jlesage/handbrake logs automatically)."),
                            required: true
                        ) {
                            TextField("handbrake", text: $viewModel.settings.handBrake.dockerContainerName)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }

                    case .httpEndpoint:
                        wizardEndpointRow(
                            title: "HandBrake Status Server",
                            info: ("HandBrake HTTP Endpoint", "http://192.168.1.x:5800/status", "Accepts either JSON status payloads or plain-text HandBrake log output."),
                            endpoint: $viewModel.handBrakeHTTPEndpoint,
                            includePath: false,
                            required: true
                        )

                    case .logFile:
                        wizardField(
                            "HandBrake Log File Path",
                            info: ("HandBrake Log File", "/Volumes/Docker/handbrake/log/hb/conversion.log", "Path to a local or mounted SMB HandBrake log file."),
                            required: true
                        ) {
                            HStack(spacing: 6) {
                                TextField("/Volumes/Docker/handbrake/log/hb/conversion.log", text: $viewModel.settings.handBrake.logPath)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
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

                    Toggle("Notify on HandBrake encode completion", isOn: $viewModel.settings.handBrake.notifyOnCompletion)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    if viewModel.settings.handBrake.mode != .logFile {
                        Toggle("Advanced Options", isOn: $showHandBrakeAdvanced)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .toggleStyle(.checkbox)

                        if showHandBrakeAdvanced {
                            VStack(alignment: .leading, spacing: 10) {
                                switch viewModel.settings.handBrake.mode {
                                case .sshDocker:
                                    HStack(spacing: 10) {
                                        wizardField("SSH Port") {
                                            TextField("22", value: $viewModel.settings.handBrake.sshPort, format: .number)
                                                .textFieldStyle(.roundedBorder)
                                                .font(.system(size: 11.5, design: .monospaced))
                                        }
                                        .frame(width: 72)

                                        wizardField(
                                            "SSH Key (optional)",
                                            info: ("SSH Identity Key", "~/.ssh/id_ed25519", "Private key path on your Mac used for non-interactive SSH (BatchMode=yes).")
                                        ) {
                                            TextField("~/.ssh/id_ed25519", text: $viewModel.settings.handBrake.sshIdentityFile)
                                                .textFieldStyle(.roundedBorder)
                                                .font(.system(size: 11.5, design: .monospaced))
                                        }
                                    }

                                    wizardField(
                                        "Remote Log Path (optional — blank reads docker logs)",
                                        info: ("Remote Log Path", "/srv/handbrake/config/log/hb/conversion.log", "Leave blank to run `docker logs --tail 250 <container>`. Set a path to tail that file via SSH instead.")
                                    ) {
                                        TextField("/mnt/appdata/handbrake/log/hb/conversion.log", text: $viewModel.settings.handBrake.remoteLogPath)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                    }

                                case .httpEndpoint:
                                    wizardField(
                                        "Endpoint Path",
                                        info: ("HandBrake Endpoint Path", "/status", "Path appended to your HandBrake HTTP server URL.")
                                    ) {
                                        TextField("/status", text: $viewModel.handBrakeHTTPEndpoint.path)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                    }

                                    wizardField("Optional API Key (Keychain)") {
                                        SecureField("Optional bearer / X-API-Key", text: $viewModel.handBrakeAPIKey)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                    }

                                    Toggle("Allow self-signed TLS for HandBrake endpoint", isOn: $viewModel.settings.handBrake.allowSelfSignedCerts)
                                        .font(.system(size: 11.5))
                                        .toggleStyle(.switch)
                                        .controlSize(.mini)

                                case .logFile:
                                    EmptyView()
                                }
                            }
                            .padding(10)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }

                    HStack(spacing: 10) {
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
                            .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.isTestingHandBrake)

                        if let msg = viewModel.handBrakeTestResultMessage {
                            Text(msg)
                                .font(.system(size: 10.5))
                                .foregroundStyle(viewModel.handBrakeTestSucceeded ? .green : .red)
                                .lineLimit(2)
                        }
                    }
                } else {
                    Text("Turn this on if HandBrake runs separately from ARM, or click Skip below to keep the HandBrake card hidden.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.62))
                        .padding(.top, 4)
                }
            }
        }
    }

    // MARK: - Step 6: One-Way Folder Backup

    private var backupStep: some View {
        wizardCard(
            icon: "arrow.up.forward.app.fill",
            tint: palette.backupAccent,
            title: "One-Way Folder Backup",
            subtitle: "Runs rsync -avh --progress strictly WITHOUT --delete so remote backups are never erased."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                wizardField(
                    "Local Source Folder",
                    info: ("Source Folder", "~/Documents/Projects", "Contents of this local folder are copied one-way to your destination using rsync -avh --progress (never --delete)."),
                    required: true
                ) {
                    HStack(spacing: 6) {
                        TextField("~/Documents/Projects", text: $viewModel.settings.offload.sourcePath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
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
                    wizardField(
                        "SSH Host",
                        info: ("SSH Backup Host", "root @ 192.168.1.x", "Remote SSH login. Requires passwordless SSH key login."),
                        required: true
                    ) {
                        HStack(alignment: .bottom, spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("User")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.55))
                                TextField("root", text: $viewModel.backupSSHEndpoint.user)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 105)
                            }
                            Text("@")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.6))
                                .padding(.bottom, 3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("IP / Hostname")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.55))
                                TextField("192.168.1.x", text: $viewModel.backupSSHEndpoint.host)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                        }
                    }

                    wizardField(
                        "Remote Folder Path",
                        info: ("Remote Backup Path", "/mnt/backups/", "Destination folder on the SSH server where files will be synced one-way."),
                        required: true
                    ) {
                        TextField("/mnt/backups/", text: $viewModel.backupSSHEndpoint.remotePath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }

                    Toggle("Mount & open companion SMB share in Finder", isOn: $viewModel.settings.offload.sshMountSMBEnabled)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.85))
                        .toggleStyle(.checkbox)

                    if viewModel.settings.offload.sshMountSMBEnabled {
                        wizardField(
                            "SMB Share URL",
                            info: ("SMB Share Link", "smb://192.168.1.x/Backups", "Adds an Open SMB shortcut on the Folder Backup card that mounts this share and opens it in Finder."),
                            required: true
                        ) {
                            TextField("smb://192.168.1.x/Backups", text: $viewModel.settings.offload.sshSMBShareURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }
                    }
                } else {
                    wizardField(
                        "Mounted SMB Destination Folder",
                        info: ("Mounted SMB Target", "/Volumes/Backups/Folder/", "Mount your SMB share in Finder first (⌘K). RackTray verifies /Volumes/<Share> is mounted before backing up."),
                        required: true
                    ) {
                        HStack(spacing: 6) {
                            TextField("/Volumes/Backups/Folder/", text: $viewModel.settings.offload.destinationTarget)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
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

                Toggle("Notify when backup completes", isOn: $viewModel.settings.notifyOnOffloadCompletion)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                if viewModel.settings.offload.targetType == .ssh {
                    Toggle("Advanced Options", isOn: $showBackupAdvanced)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .toggleStyle(.checkbox)

                    if showBackupAdvanced {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                wizardField("SSH Port") {
                                    TextField("22", value: $viewModel.settings.offload.sshPort, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                                .frame(width: 72)

                                wizardField(
                                    "SSH Key (optional)",
                                    info: ("SSH Identity Key", "~/.ssh/id_ed25519", "Private key path on your Mac used for non-interactive SSH.")
                                ) {
                                    TextField("~/.ssh/id_ed25519", text: $viewModel.settings.offload.sshIdentityFile)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                            }
                        }
                        .padding(10)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - Step 7: Complete

    private var completeStep: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 4)

            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.22))
                    .frame(width: 82, height: 82)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.green.gradient)
            }

            VStack(spacing: 6) {
                Text("You're all set up!")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("RackTray is ready in your menu bar. Skipped modules have been hidden automatically and can be re-enabled anytime in Settings.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }

            // Summary of enabled vs hidden modules
            HStack(spacing: 8) {
                summaryPill("Proxmox VE", active: viewModel.settings.showProxmoxModule)
                summaryPill("ARM Ripper", active: viewModel.settings.showRipperModule)
                summaryPill("HandBrake", active: viewModel.settings.handBrake.enabled && viewModel.settings.showHandBrakeModule)
                summaryPill("Folder Backup", active: viewModel.settings.showBackupModule)
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    "Start RackTray at Login",
                    isOn: Binding(
                        get: { viewModel.startAtLogin },
                        set: { viewModel.setStartAtLogin($0) }
                    )
                )
                .font(.system(size: 12))
                .toggleStyle(.checkbox)
                .disabled(!viewModel.isLoginItemAvailable)

                Toggle(
                    "Show Desktop Glass Widget on Wallpaper",
                    isOn: Binding(
                        get: { viewModel.settings.desktopWidget.enabled },
                        set: { enabled in
                            var next = viewModel.settings.desktopWidget
                            next.enabled = enabled
                            viewModel.updateDesktopWidget(next)
                        }
                    )
                )
                .font(.system(size: 12))
                .toggleStyle(.checkbox)
            }
            .padding(14)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.7))

            Spacer(minLength: 4)
        }
    }

    private func summaryPill(_ label: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: active ? "checkmark.circle.fill" : "eye.slash")
                .font(.system(size: 10))
                .foregroundStyle(active ? .green : .white.opacity(0.45))
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(active ? .white : .white.opacity(0.5))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.white.opacity(active ? 0.12 : 0.05), in: Capsule())
    }

    // MARK: - Footer Navigation Bar

    private var footerBar: some View {
        HStack(spacing: 10) {
            if step == .welcome {
                Button("Skip Setup") {
                    viewModel.completeOnboarding()
                    onDismiss(false)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
            } else {
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        validationError = nil
                        if let prev = WizardStep(rawValue: step.rawValue - 1) {
                            step = prev
                        }
                    }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            Spacer()

            if isModuleStep(step) {
                Button {
                    skipCurrentModule()
                } label: {
                    Text("Skip (Hide Module)")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if step == .complete {
                Button {
                    viewModel.completeOnboarding()
                    onDismiss(true)
                } label: {
                    Text("Open RackTray")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)
                .controlSize(.regular)
            } else {
                Button {
                    advanceFromCurrentStep()
                } label: {
                    Text(step == .welcome ? "Get Started" : "Continue")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)
                .controlSize(.regular)
            }
        }
    }

    private func isModuleStep(_ s: WizardStep) -> Bool {
        switch s {
        case .proxmox, .armRipper, .handBrake, .folderBackup:
            return true
        case .welcome, .lookAndFeel, .complete:
            return false
        }
    }

    private var activeValidationError: String? {
        guard validationError != nil else { return nil }
        let missing = missingRequiredFields(for: step)
        guard !missing.isEmpty else { return nil }
        return "Required: \(missing.joined(separator: ", ")) — or click Skip (Hide Module)."
    }

    private func missingRequiredFields(for s: WizardStep) -> [String] {
        func isBlank(_ value: String) -> Bool {
            value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        switch s {
        case .proxmox:
            var missing: [String] = []
            if isBlank(viewModel.proxmoxEndpoint.host) { missing.append("IP / Hostname") }
            if isBlank(viewModel.settings.proxmoxTokenID) { missing.append("API Token ID") }
            if isBlank(viewModel.proxmoxTokenSecret) { missing.append("API Token Secret") }
            return missing

        case .armRipper:
            switch viewModel.settings.ripperMode {
            case .httpEndpoint:
                return isBlank(viewModel.armEndpoint.host) ? ["IP / Hostname"] : []
            case .logFile:
                return isBlank(viewModel.settings.ripperLogPath) ? ["Log File Path"] : []
            }

        case .handBrake:
            guard viewModel.settings.handBrake.enabled else { return [] }
            switch viewModel.settings.handBrake.mode {
            case .sshDocker:
                var missing: [String] = []
                if isBlank(viewModel.handBrakeSSHEndpoint.host) { missing.append("IP / Hostname") }
                if isBlank(viewModel.settings.handBrake.dockerContainerName) && isBlank(viewModel.settings.handBrake.remoteLogPath) {
                    missing.append("Container Name")
                }
                return missing
            case .httpEndpoint:
                return isBlank(viewModel.handBrakeHTTPEndpoint.host) ? ["IP / Hostname"] : []
            case .logFile:
                return isBlank(viewModel.settings.handBrake.logPath) ? ["Log File Path"] : []
            }

        case .folderBackup:
            var missing: [String] = []
            if isBlank(viewModel.settings.offload.sourcePath) { missing.append("Local Source Folder") }
            switch viewModel.settings.offload.targetType {
            case .ssh:
                if isBlank(viewModel.backupSSHEndpoint.host) { missing.append("IP / Hostname") }
                if isBlank(viewModel.backupSSHEndpoint.remotePath) { missing.append("Remote Folder Path") }
                if viewModel.settings.offload.sshMountSMBEnabled && isBlank(viewModel.settings.offload.sshSMBShareURL) {
                    missing.append("SMB Share URL")
                }
            case .smb:
                if isBlank(viewModel.settings.offload.destinationTarget) { missing.append("Mounted SMB Destination") }
            }
            return missing

        case .welcome, .lookAndFeel, .complete:
            return []
        }
    }

    private func skipCurrentModule() {
        validationError = nil
        switch step {
        case .proxmox:
            viewModel.settings.showProxmoxModule = false
            skippedModules.insert("proxmox")
        case .armRipper:
            viewModel.settings.showRipperModule = false
            skippedModules.insert("arm")
        case .handBrake:
            viewModel.settings.handBrake.enabled = false
            viewModel.settings.showHandBrakeModule = false
            skippedModules.insert("handbrake")
        case .folderBackup:
            viewModel.settings.showBackupModule = false
            skippedModules.insert("backup")
        default:
            break
        }
        advanceToNextStep()
    }

    private func advanceFromCurrentStep() {
        let missing = missingRequiredFields(for: step)
        if !missing.isEmpty {
            withAnimation(.snappy(duration: 0.2)) {
                validationError = "Required: \(missing.joined(separator: ", ")) — or click Skip (Hide Module)."
            }
            return
        }

        validationError = nil
        switch step {
        case .proxmox:
            viewModel.settings.showProxmoxModule = true
        case .armRipper:
            viewModel.settings.showRipperModule = true
        case .handBrake:
            viewModel.settings.showHandBrakeModule = true
        case .folderBackup:
            viewModel.settings.showBackupModule = true
        default:
            break
        }
        advanceToNextStep()
    }

    private func advanceToNextStep() {
        withAnimation(.snappy(duration: 0.25)) {
            if let next = WizardStep(rawValue: step.rawValue + 1) {
                step = next
            }
        }
    }

    // MARK: - Helpers

    private func wizardCard<Content: View>(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint.opacity(0.22))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(tint)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(2)
                }
            }

            ScrollView {
                content()
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                    )
            }
            .scrollIndicators(.automatic)
        }
        .padding(.top, 4)
    }

    private func wizardEndpointRow(
        title: String,
        info: (title: String, example: String?, detail: String),
        endpoint: Binding<EndpointURLParts>,
        includePath: Bool,
        required: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                    if required {
                        Text("*")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.orange)
                    }
                    FieldInfoButton(title: info.title, example: info.example, detail: info.detail)
                }

                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Protocol")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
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
                            .foregroundStyle(.white.opacity(0.55))
                        TextField("192.168.1.x", text: endpoint.host)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Port")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                        TextField("Port", text: endpoint.port)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                            .frame(width: 68)
                    }
                }
            }

            if includePath {
                wizardField("Path") {
                    TextField("/json?mode=joblist", text: endpoint.path)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }
            }
        }
    }

    private func wizardField<Content: View>(
        _ label: String,
        info: (title: String, example: String?, detail: String)? = nil,
        required: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                if required {
                    Text("*")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.orange)
                }
                if let info {
                    FieldInfoButton(title: info.title, example: info.example, detail: info.detail)
                }
            }
            content()
        }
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
}

/// Animated ambient moving circular gradient blobs matching RackTray's signature DMG look.
private struct AmbientBlobsBackground: View {
    let primary: Color
    let secondary: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.07, green: 0.09, blue: 0.14),
                            Color(red: 0.11, green: 0.13, blue: 0.21)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    // Drifting primary blob #1
                    Circle()
                        .fill(primary.opacity(0.36))
                        .frame(width: 280, height: 280)
                        .blur(radius: 68)
                        .position(
                            x: w * 0.28 + CGFloat(cos(t * 0.42)) * 75,
                            y: h * 0.34 + CGFloat(sin(t * 0.35)) * 55
                        )

                    // Drifting secondary blob #1
                    Circle()
                        .fill(secondary.opacity(0.40))
                        .frame(width: 310, height: 310)
                        .blur(radius: 74)
                        .position(
                            x: w * 0.72 + CGFloat(sin(t * 0.38)) * 70,
                            y: h * 0.64 + CGFloat(cos(t * 0.31)) * 60
                        )

                    // Subtle accent blob #2
                    Circle()
                        .fill(primary.opacity(0.22))
                        .frame(width: 210, height: 210)
                        .blur(radius: 58)
                        .position(
                            x: w * 0.65 + CGFloat(cos(t * 0.29 + 1.8)) * 85,
                            y: h * 0.24 + CGFloat(sin(t * 0.44 + 0.9)) * 45
                        )

                    // Subtle secondary blob #2
                    Circle()
                        .fill(secondary.opacity(0.24))
                        .frame(width: 220, height: 220)
                        .blur(radius: 60)
                        .position(
                            x: w * 0.25 + CGFloat(sin(t * 0.33 + 2.4)) * 65,
                            y: h * 0.76 + CGFloat(cos(t * 0.40 + 1.2)) * 45
                        )
                }
            }
        }
        .ignoresSafeArea()
    }
}
