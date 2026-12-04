import AppKit
import RackTrayCore
import SwiftUI

public struct SettingsView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                proxmoxSettingsCard
                ripperSettingsCard
                offloadSettingsCard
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

    // MARK: - Proxmox VE Settings

    private var proxmoxSettingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(title: "Proxmox VE", systemImage: "server.rack", tint: .orange)

                labeledField("Host URL") {
                    TextField("https://192.168.1.10:8006", text: $viewModel.settings.proxmoxHostURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }

                labeledField("Node Name (blank = auto-detect)") {
                    TextField("pve", text: $viewModel.settings.proxmoxNodeName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }

                labeledField("API Token ID") {
                    TextField("root@pam!racktray", text: $viewModel.settings.proxmoxTokenID)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }

                labeledField("API Token Secret (Stored in macOS Keychain)") {
                    SecureField("xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", text: $viewModel.proxmoxTokenSecret)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }

                labeledField("Watched LXC Names (comma-separated)") {
                    TextField("Jellyfin, Nginx, Portainer", text: $viewModel.settings.watchedContainersCSV)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                }

                Toggle("Allow self-signed TLS certificates (scoped to host)", isOn: $viewModel.settings.allowSelfSignedCerts)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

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
                    title: viewModel.settings.handBrake.enabled ? "ARM Ripper" : "Disc Ripper (ARM / HandBrake)",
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
                    labeledField("ARM JSON Endpoint URL") {
                        TextField("http://192.168.1.25:8080/json?mode=joblist", text: $viewModel.settings.ripperEndpointURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }

                    labeledField("Optional API Key (Keychain)") {
                        SecureField("Optional bearer / X-API-Key", text: $viewModel.ripperAPIKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }

                    Toggle("Allow self-signed TLS for ARM endpoint", isOn: $viewModel.settings.ripperAllowSelfSignedCerts)
                        .font(.system(size: 11))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                } else {
                    labeledField("ARM / HandBrake Log File Path") {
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

                Toggle("Notify on ARM disc rip completion", isOn: $viewModel.settings.notifyOnRipCompletion)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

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
                labeledField("Docker Host SSH (user@host)") {
                    TextField("root@192.168.1.10", text: $viewModel.settings.handBrake.sshTarget)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }

                HStack(spacing: 8) {
                    labeledField("SSH Port") {
                        TextField("22", value: $viewModel.settings.handBrake.sshPort, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 68)
                    }

                    labeledField("SSH Key (optional)") {
                        TextField("~/.ssh/id_ed25519", text: $viewModel.settings.handBrake.sshIdentityFile)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }
                }

                labeledField("Docker Container Name (e.g. jlesage/handbrake)") {
                    TextField("handbrake", text: $viewModel.settings.handBrake.dockerContainerName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }

                labeledField("Remote Log Path (optional — blank reads docker logs)") {
                    TextField("/mnt/appdata/handbrake/log/hb/conversion.log", text: $viewModel.settings.handBrake.remoteLogPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }

            case .httpEndpoint:
                labeledField("HandBrake Status Endpoint URL") {
                    TextField("http://192.168.1.10:5800/status", text: $viewModel.settings.handBrake.endpointURL)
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

            Toggle("Notify on HandBrake encode completion", isOn: $viewModel.settings.handBrake.notifyOnCompletion)
                .font(.system(size: 11))
                .toggleStyle(.switch)
                .controlSize(.mini)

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

    // MARK: - Offload Settings

    private var offloadSettingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(
                    title: "Music / Project Offload",
                    systemImage: "arrow.up.forward.app.fill",
                    tint: .teal,
                    trailingText: "No --delete"
                )

                labeledField("Local Source Folder") {
                    HStack(spacing: 6) {
                        TextField("~/Music/Projects", text: $viewModel.settings.offload.sourcePath)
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
                    labeledField("SSH Destination (user@host:/remote/path/)") {
                        TextField("logan@nas.local:/mnt/tank/music/", text: $viewModel.settings.offload.destinationTarget)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }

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
                } else {
                    labeledField("Mounted SMB Destination Folder") {
                        HStack(spacing: 6) {
                            TextField("/Volumes/Media/Music/", text: $viewModel.settings.offload.destinationTarget)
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

                Toggle("Notify when offload completes", isOn: $viewModel.settings.notifyOnOffloadCompletion)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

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
        }
    }

    // MARK: - General Settings

    private var generalSettingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderRow(title: "General", systemImage: "slider.horizontal.3", tint: .secondary)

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
            }
        }
    }

    // MARK: - Helpers

    private func labeledField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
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
