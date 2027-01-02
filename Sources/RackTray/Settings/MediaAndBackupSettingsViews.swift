import AppKit
import RackTrayCore
import SwiftUI
import UniformTypeIdentifiers

private typealias ViewState<Value> = SwiftUI.State<Value>

// MARK: - macOS System Settings Style Drill-Down Building Blocks

struct SettingsDrillRow: View {
    let title: String
    let subtitle: String
    let systemImage: String?
    let iconColor: Color
    let trailingStatus: String?
    let trailingStatusColor: Color
    let action: () -> Void

    init(
        title: String,
        subtitle: String,
        systemImage: String? = nil,
        iconColor: Color = .accentColor,
        trailingStatus: String? = nil,
        trailingStatusColor: Color = .secondary,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.iconColor = iconColor
        self.trailingStatus = trailingStatus
        self.trailingStatusColor = trailingStatusColor
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let systemImage {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(iconColor.gradient)
                            .frame(width: 24, height: 24)
                        Image(systemName: systemImage)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                if let trailingStatus {
                    Text(trailingStatus)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(trailingStatusColor)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsDrillBackBar<Trailing: View>: View {
    let backTitle: String
    let currentTitle: String
    let onBack: () -> Void
    let trailing: Trailing

    init(
        backTitle: String,
        currentTitle: String,
        onBack: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.backTitle = backTitle
        self.currentTitle = currentTitle
        self.onBack = onBack
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                    Text(backTitle)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)

            Text("/")
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)

            Text(currentTitle)
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)

            Spacer()

            trailing
        }
        .padding(.bottom, 2)
    }
}

/// Grouped container matching RackTray's `SettingsCard` palette with flush macOS-style row dividers.
struct SettingsGroupedContainer<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 0.75)
        )
    }
}

// MARK: - Media Pipeline Drill-Down Settings (ARM, Engram, HandBrake)

enum MediaPipelineRoute: Equatable {
    case root
    case armList
    case armEdit(UUID)
    case engramList
    case engramEdit(UUID)
    case handBrakeList
    case handBrakeEdit(UUID)
}

struct MediaPipelineSettingsView: View {
    @Bindable var viewModel: HUDViewModel
    let resetTrigger: Int

    @ViewState private var route: MediaPipelineRoute = .root

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch route {
            case .root:
                rootView
            case .armList:
                armListView
            case .armEdit(let id):
                armEditorView(id: id)
            case .engramList:
                engramListView
            case .engramEdit(let id):
                engramEditorView(id: id)
            case .handBrakeList:
                handBrakeListView
            case .handBrakeEdit(let id):
                handBrakeEditorView(id: id)
            }
        }
        .onChange(of: resetTrigger) { _, _ in
            route = .root
        }
    }

    // MARK: Root Category List

    private var rootView: some View {
        let palette = viewModel.themePalette
        let armCount = viewModel.settings.armInstances.count
        let engramCount = viewModel.settings.engramInstances.count
        let hbCount = viewModel.settings.handBrakeInstances.count

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Media Pipeline")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("Configure one or more ARM rippers, Engram instances, and HandBrake encoding servers.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            SettingsGroupedContainer {
                SettingsDrillRow(
                    title: "ARM Rippers",
                    subtitle: armSummary(count: armCount),
                    systemImage: "opticaldisc",
                    iconColor: palette.armAccent,
                    trailingStatus: viewModel.settings.showRipperModule ? "Shown" : "Hidden",
                    trailingStatusColor: viewModel.settings.showRipperModule ? .green : .secondary
                ) {
                    withAnimation(.snappy(duration: 0.2)) { route = .armList }
                }

                Divider().padding(.leading, 46)

                SettingsDrillRow(
                    title: "Engram",
                    subtitle: engramSummary(count: engramCount),
                    systemImage: "sparkles.tv",
                    iconColor: palette.engramAccent,
                    trailingStatus: viewModel.settings.showEngramModule ? "Shown" : "Hidden",
                    trailingStatusColor: viewModel.settings.showEngramModule ? .green : .secondary
                ) {
                    withAnimation(.snappy(duration: 0.2)) { route = .engramList }
                }

                Divider().padding(.leading, 46)

                SettingsDrillRow(
                    title: "HandBrake Servers",
                    subtitle: handBrakeSummary(count: hbCount),
                    systemImage: "film.stack",
                    iconColor: palette.handBrakeAccent,
                    trailingStatus: (viewModel.settings.showHandBrakeModule && viewModel.settings.hasAnyEnabledHandBrake) ? "Shown" : "Off",
                    trailingStatusColor: (viewModel.settings.showHandBrakeModule && viewModel.settings.hasAnyEnabledHandBrake) ? .green : .secondary
                ) {
                    withAnimation(.snappy(duration: 0.2)) { route = .handBrakeList }
                }
            }
        }
    }

    private func armSummary(count: Int) -> String {
        guard count > 0 else { return "No instances configured" }
        let names = viewModel.settings.armInstances.map(\.displayName).prefix(2).joined(separator: ", ")
        return count == 1 ? names : "\(count) instances · \(names)"
    }

    private func engramSummary(count: Int) -> String {
        guard count > 0 else { return "Monitor Jsakkos/engram via HTTP, SSH/Docker, or log file" }
        let names = viewModel.settings.engramInstances.map(\.displayName).prefix(2).joined(separator: ", ")
        return count == 1 ? names : "\(count) instances · \(names)"
    }

    private func handBrakeSummary(count: Int) -> String {
        guard count > 0 else { return "No separate HandBrake servers configured" }
        let names = viewModel.settings.handBrakeInstances.map(\.displayName).prefix(2).joined(separator: ", ")
        return count == 1 ? names : "\(count) servers · \(names)"
    }

    // MARK: ARM List & Editor

    private var armListView: some View {
        let palette = viewModel.themePalette
        return VStack(alignment: .leading, spacing: 12) {
            SettingsDrillBackBar(
                backTitle: "Media Pipeline",
                currentTitle: "ARM Rippers",
                onBack: { withAnimation(.snappy(duration: 0.2)) { route = .root } }
            ) {
                Button {
                    let created = viewModel.addARMInstance()
                    withAnimation(.snappy(duration: 0.2)) { route = .armEdit(created.id) }
                } label: {
                    Label("Add ARM", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.armAccent)
                .controlSize(.small)
            }

            SettingsGroupedContainer {
                HStack {
                    Text("Show ARM Ripper Module in HUD")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Toggle("", isOn: $viewModel.settings.showRipperModule)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }

            if viewModel.settings.armInstances.isEmpty {
                emptyInstancesCard(
                    title: "No ARM Rippers Added",
                    subtitle: "Add an Automatic Ripping Machine HTTP endpoint or log file to monitor disc rips.",
                    buttonTitle: "Add ARM Instance",
                    tint: palette.armAccent
                ) {
                    let created = viewModel.addARMInstance()
                    withAnimation(.snappy(duration: 0.2)) { route = .armEdit(created.id) }
                }
            } else {
                SettingsGroupedContainer {
                    ForEach(Array(viewModel.settings.armInstances.enumerated()), id: \.element.id) { idx, inst in
                        if idx > 0 { Divider().padding(.leading, 12) }
                        SettingsDrillRow(
                            title: inst.displayName,
                            subtitle: inst.mode == .httpEndpoint
                                ? (inst.endpointURL.isEmpty ? "HTTP Endpoint · Not configured" : "HTTP · \(inst.endpointURL)")
                                : (inst.logPath.isEmpty ? "Log File · Not configured" : "Log · \(inst.logPath)"),
                            trailingStatus: inst.enabled ? (inst.isConfigured ? "Enabled" : "Setup") : "Disabled",
                            trailingStatusColor: inst.enabled ? (inst.isConfigured ? .green : .orange) : .secondary
                        ) {
                            withAnimation(.snappy(duration: 0.2)) { route = .armEdit(inst.id) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func armEditorView(id: UUID) -> some View {
        if let idx = viewModel.settings.armInstances.firstIndex(where: { $0.id == id }) {
            ARMInstanceEditor(
                viewModel: viewModel,
                instance: $viewModel.settings.armInstances[idx],
                onBack: { withAnimation(.snappy(duration: 0.2)) { route = .armList } },
                onDelete: {
                    viewModel.deleteARMInstance(id: id)
                    withAnimation(.snappy(duration: 0.2)) { route = .armList }
                }
            )
        } else {
            armListView
        }
    }

    // MARK: Engram List & Editor

    private var engramListView: some View {
        let palette = viewModel.themePalette
        return VStack(alignment: .leading, spacing: 12) {
            SettingsDrillBackBar(
                backTitle: "Media Pipeline",
                currentTitle: "Engram",
                onBack: { withAnimation(.snappy(duration: 0.2)) { route = .root } }
            ) {
                Button {
                    let created = viewModel.addEngramInstance()
                    withAnimation(.snappy(duration: 0.2)) { route = .engramEdit(created.id) }
                } label: {
                    Label("Add Engram", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.engramAccent)
                .controlSize(.small)
            }

            SettingsGroupedContainer {
                HStack {
                    Text("Show Engram Module in HUD")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Toggle("", isOn: $viewModel.settings.showEngramModule)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }

            if viewModel.settings.engramInstances.isEmpty {
                emptyInstancesCard(
                    title: "No Engram Instances Added",
                    subtitle: "Connect Jsakkos/engram via HTTP API (:8000), SSH/Docker logs, or a local engram.log file.",
                    buttonTitle: "Add Engram Instance",
                    tint: palette.engramAccent
                ) {
                    let created = viewModel.addEngramInstance()
                    withAnimation(.snappy(duration: 0.2)) { route = .engramEdit(created.id) }
                }
            } else {
                SettingsGroupedContainer {
                    ForEach(Array(viewModel.settings.engramInstances.enumerated()), id: \.element.id) { idx, inst in
                        if idx > 0 { Divider().padding(.leading, 12) }
                        let sub: String = switch inst.mode {
                        case .httpEndpoint:
                            inst.endpointURL.isEmpty ? "HTTP API · Not configured" : "HTTP · \(inst.endpointURL)"
                        case .sshDocker:
                            inst.sshTarget.isEmpty ? "SSH / Docker · Not configured" : "SSH/Docker · \(inst.sshTarget)/\(inst.dockerContainerName)"
                        case .logFile:
                            inst.logPath.isEmpty ? "Log File · Not configured" : "Log · \(inst.logPath)"
                        }
                        SettingsDrillRow(
                            title: inst.displayName,
                            subtitle: sub,
                            trailingStatus: inst.enabled ? (inst.isConfigured ? "Enabled" : "Setup") : "Disabled",
                            trailingStatusColor: inst.enabled ? (inst.isConfigured ? .green : .orange) : .secondary
                        ) {
                            withAnimation(.snappy(duration: 0.2)) { route = .engramEdit(inst.id) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func engramEditorView(id: UUID) -> some View {
        if let idx = viewModel.settings.engramInstances.firstIndex(where: { $0.id == id }) {
            EngramInstanceEditor(
                viewModel: viewModel,
                instance: $viewModel.settings.engramInstances[idx],
                onBack: { withAnimation(.snappy(duration: 0.2)) { route = .engramList } },
                onDelete: {
                    viewModel.deleteEngramInstance(id: id)
                    withAnimation(.snappy(duration: 0.2)) { route = .engramList }
                }
            )
        } else {
            engramListView
        }
    }

    // MARK: HandBrake List & Editor

    private var handBrakeListView: some View {
        let palette = viewModel.themePalette
        let sshTemplate = viewModel.settings.handBrakeInstances.first(where: { $0.mode == .sshDocker && !$0.sshTarget.isEmpty })

        return VStack(alignment: .leading, spacing: 12) {
            SettingsDrillBackBar(
                backTitle: "Media Pipeline",
                currentTitle: "HandBrake Servers",
                onBack: { withAnimation(.snappy(duration: 0.2)) { route = .root } }
            ) {
                Button {
                    let created = viewModel.addHandBrakeInstance()
                    withAnimation(.snappy(duration: 0.2)) { route = .handBrakeEdit(created.id) }
                } label: {
                    Label("Add Server", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.handBrakeAccent)
                .controlSize(.small)
            }

            SettingsGroupedContainer {
                HStack {
                    Text("Show HandBrake Module in HUD")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Toggle("", isOn: $viewModel.settings.showHandBrakeModule)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }

            if viewModel.settings.handBrakeInstances.isEmpty {
                emptyInstancesCard(
                    title: "No Separate HandBrake Servers",
                    subtitle: "Track one or more HandBrake Docker containers (e.g. Movies & TV Shows) via SSH/Docker, HTTP, or log file.",
                    buttonTitle: "Add HandBrake Server",
                    tint: palette.handBrakeAccent
                ) {
                    let created = viewModel.addHandBrakeInstance()
                    withAnimation(.snappy(duration: 0.2)) { route = .handBrakeEdit(created.id) }
                }
            } else {
                SettingsGroupedContainer {
                    ForEach(Array(viewModel.settings.handBrakeInstances.enumerated()), id: \.element.id) { idx, inst in
                        if idx > 0 { Divider().padding(.leading, 12) }
                        let sub: String = switch inst.mode {
                        case .sshDocker:
                            inst.sshTarget.isEmpty ? "SSH / Docker · Not configured" : "SSH/Docker · \(inst.sshTarget)/\(inst.dockerContainerName)"
                        case .httpEndpoint:
                            inst.endpointURL.isEmpty ? "HTTP · Not configured" : "HTTP · \(inst.endpointURL)"
                        case .logFile:
                            inst.logPath.isEmpty ? "Log · Not configured" : "Log · \(inst.logPath)"
                        }
                        SettingsDrillRow(
                            title: inst.displayName,
                            subtitle: sub,
                            trailingStatus: inst.enabled ? (inst.isConfigured ? "Enabled" : "Setup") : "Disabled",
                            trailingStatusColor: inst.enabled ? (inst.isConfigured ? .green : .orange) : .secondary
                        ) {
                            withAnimation(.snappy(duration: 0.2)) { route = .handBrakeEdit(inst.id) }
                        }
                    }
                }

                if let sshTemplate {
                    Button {
                        let created = viewModel.addHandBrakeInstance(duplicatingSSHHostFrom: sshTemplate)
                        withAnimation(.snappy(duration: 0.2)) { route = .handBrakeEdit(created.id) }
                    } label: {
                        Label("Add Another Container on \(sshTemplate.sshTarget)", systemImage: "plus.square.on.square")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }
            }
        }
    }

    @ViewBuilder
    private func handBrakeEditorView(id: UUID) -> some View {
        if let idx = viewModel.settings.handBrakeInstances.firstIndex(where: { $0.id == id }) {
            HandBrakeInstanceEditor(
                viewModel: viewModel,
                instance: $viewModel.settings.handBrakeInstances[idx],
                onBack: { withAnimation(.snappy(duration: 0.2)) { route = .handBrakeList } },
                onDelete: {
                    viewModel.deleteHandBrakeInstance(id: id)
                    withAnimation(.snappy(duration: 0.2)) { route = .handBrakeList }
                }
            )
        } else {
            handBrakeListView
        }
    }

    private func emptyInstancesCard(
        title: String,
        subtitle: String,
        buttonTitle: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        SettingsGroupedContainer {
            VStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(buttonTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                    .controlSize(.small)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(18)
        }
    }
}

// MARK: - Individual Instance Editors

private struct ARMInstanceEditor: View {
    @Bindable var viewModel: HUDViewModel
    @Binding var instance: ARMInstanceConfig
    let onBack: () -> Void
    let onDelete: () -> Void

    @ViewState private var endpointParts = EndpointURLParts(scheme: .http, host: "", port: "8080", path: "/json?mode=joblist")
    @ViewState private var showAdvanced = false

    var body: some View {
        let palette = viewModel.themePalette
        let apiKeyBinding = Binding<String>(
            get: { viewModel.armAPIKeys[instance.id] ?? "" },
            set: { viewModel.armAPIKeys[instance.id] = $0 }
        )

        return VStack(alignment: .leading, spacing: 12) {
            SettingsDrillBackBar(backTitle: "ARM Rippers", currentTitle: instance.displayName, onBack: onBack) {
                Button(role: .destructive, action: onDelete) {
                    Label("Delete", systemImage: "trash")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            SettingsGroupedContainer {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text("Label")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        TextField("e.g. Pi Ripper 1", text: $instance.name)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        Toggle("Enabled", isOn: $instance.enabled)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }

                    Picker("Source", selection: $instance.mode) {
                        ForEach(RipperSourceMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if instance.mode == .httpEndpoint {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Host / IP").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("192.168.1.20 or arm.local", text: $endpointParts.host)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Port").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("8080", text: $endpointParts.port)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 68)
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("API Key (Keychain, optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            SecureField("Optional ARM API key", text: apiKeyBinding)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }

                        DisclosureGroup("Advanced Endpoint Options", isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 8) {
                                Picker("Protocol", selection: $endpointParts.scheme) {
                                    ForEach(URLSchemeOption.allCases) { opt in
                                        Text(opt.rawValue.uppercased()).tag(opt)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 160)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("JSON Path").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    TextField("/json?mode=joblist", text: $endpointParts.path)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Web GUI URL Override (optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    TextField("Auto-derived from Host:Port", text: $instance.webGUIURL)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }

                                Toggle("Allow self-signed TLS certificate", isOn: $instance.allowSelfSignedCerts)
                                    .font(.system(size: 11.5))
                                    .toggleStyle(.switch)
                                    .controlSize(.mini)
                            }
                            .padding(.top, 6)
                        }
                        .font(.system(size: 11, weight: .medium))
                    } else {
                        HStack(spacing: 6) {
                            TextField("/Volumes/arm/logs/arm.log", text: $instance.logPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                            Button("Browse…") {
                                if let path = pickFilePath() {
                                    instance.logPath = path
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Web GUI URL (optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            TextField("http://arm-pi.local:8080", text: $instance.webGUIURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }
                    }

                    Divider()

                    Toggle("Notify when disc rip completes", isOn: $instance.notifyOnCompletion)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    testRow(for: instance.id, tint: palette.armAccent) {
                        syncPartsToInstance()
                        Task { await viewModel.testARMInstance(instance) }
                    }
                }
                .padding(14)
            }
        }
        .onAppear {
            endpointParts = EndpointURLParts.parse(
                instance.endpointURL,
                defaultScheme: .http,
                defaultPort: "8080",
                defaultPath: "/json?mode=joblist"
            )
        }
        .onChange(of: endpointParts) { _, _ in
            syncPartsToInstance()
        }
    }

    private func syncPartsToInstance() {
        instance.endpointURL = endpointParts.composedURLString(includePath: true)
    }

    @ViewBuilder
    private func testRow(for id: UUID, tint: Color, action: @escaping () -> Void) -> some View {
        let isTesting = viewModel.testingInstanceIDs.contains(id)
        let msg = viewModel.instanceTestMessages[id]
        let ok = viewModel.instanceTestSucceeded[id] == true

        HStack(spacing: 8) {
            Button(action: action) {
                HStack(spacing: 5) {
                    if isTesting {
                        ProgressView().controlSize(.mini).scaleEffect(0.75)
                    } else {
                        Image(systemName: "bolt.horizontal.circle")
                    }
                    Text(isTesting ? "Testing…" : "Test Connection")
                }
                .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isTesting)

            if let msg {
                Text(msg)
                    .font(.system(size: 10.5))
                    .foregroundStyle(ok ? .green : .red)
                    .lineLimit(2)
            }
        }
    }
}

private struct EngramInstanceEditor: View {
    @Bindable var viewModel: HUDViewModel
    @Binding var instance: EngramInstanceConfig
    let onBack: () -> Void
    let onDelete: () -> Void

    @ViewState private var endpointParts = EndpointURLParts(scheme: .http, host: "", port: "8000", path: "")
    @ViewState private var sshParts = SSHTargetParts(user: "root", host: "")
    @ViewState private var showAdvanced = false

    var body: some View {
        let apiKeyBinding = Binding<String>(
            get: { viewModel.engramAPIKeys[instance.id] ?? "" },
            set: { viewModel.engramAPIKeys[instance.id] = $0 }
        )

        return VStack(alignment: .leading, spacing: 12) {
            SettingsDrillBackBar(backTitle: "Engram", currentTitle: instance.displayName, onBack: onBack) {
                Button(role: .destructive, action: onDelete) {
                    Label("Delete", systemImage: "trash")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            SettingsGroupedContainer {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text("Label")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        TextField("e.g. Living Room Engram", text: $instance.name)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        Toggle("Enabled", isOn: $instance.enabled)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }

                    Picker("Source Mode", selection: $instance.mode) {
                        ForEach(EngramSourceMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch instance.mode {
                    case .httpEndpoint:
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Host / IP").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("192.168.1.30 or engram.local", text: $endpointParts.host)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Port").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("8000", text: $endpointParts.port)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 68)
                            }
                        }

                        Text("Polls GET /api/jobs and /api/jobs/{id}/titles for progress, speed, ETA, current TV episode, and remaining count.")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)

                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.blue)
                                .padding(.top, 1)
                            Text("In Engram, open Settings → Preferences → Network Access and enable \"Allow Access From Other Devices on My Network (LAN)\" — otherwise RackTray will time out.")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .padding(7)
                        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                        DisclosureGroup("Advanced HTTP Options", isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 8) {
                                Picker("Protocol", selection: $endpointParts.scheme) {
                                    ForEach(URLSchemeOption.allCases) { opt in
                                        Text(opt.rawValue.uppercased()).tag(opt)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 160)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("API Key / Reverse Proxy Token (Keychain, optional)")
                                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    SecureField("Optional Bearer / X-API-Key", text: apiKeyBinding)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Web GUI URL Override (optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    TextField("Auto-derived from Host:Port", text: $instance.webGUIURL)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }

                                Toggle("Allow self-signed TLS certificate", isOn: $instance.allowSelfSignedCerts)
                                    .font(.system(size: 11.5))
                                    .toggleStyle(.switch)
                                    .controlSize(.mini)
                            }
                            .padding(.top, 6)
                        }
                        .font(.system(size: 11, weight: .medium))

                    case .sshDocker:
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("SSH User").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("root", text: $sshParts.user)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 90)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("SSH Host / IP").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("192.168.1.30", text: $sshParts.host)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Container").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("engram", text: $instance.dockerContainerName)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 110)
                            }
                        }

                        DisclosureGroup("Advanced SSH & Web GUI Options", isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("SSH Port").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                        TextField("22", value: $instance.sshPort, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .frame(width: 72)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("SSH Identity Key (optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                        TextField("~/.ssh/id_ed25519", text: $instance.sshIdentityFile)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                    }
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Remote Log Path Override (optional — leave blank for docker logs)")
                                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    TextField("~/.engram/engram.log", text: $instance.remoteLogPath)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Web GUI URL Override (default http://<host>:8000)")
                                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    TextField("http://engram.local:8000", text: $instance.webGUIURL)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                            }
                            .padding(.top, 6)
                        }
                        .font(.system(size: 11, weight: .medium))

                    case .logFile:
                        HStack(spacing: 6) {
                            TextField("~/.engram/engram.log", text: $instance.logPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                            Button("Browse…") {
                                if let path = pickFilePath() {
                                    instance.logPath = path
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Web GUI URL (optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            TextField("http://engram.local:8000", text: $instance.webGUIURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }
                    }

                    Divider()

                    Toggle("Notify when a job needs Human Review (Review Needed)", isOn: $instance.notifyOnReviewNeeded)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Toggle("Notify when Engram job completes", isOn: $instance.notifyOnCompletion)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    let isTesting = viewModel.testingInstanceIDs.contains(instance.id)
                    let msg = viewModel.instanceTestMessages[instance.id]
                    let ok = viewModel.instanceTestSucceeded[instance.id] == true

                    HStack(spacing: 8) {
                        Button {
                            syncPartsToInstance()
                            Task { await viewModel.testEngramInstance(instance) }
                        } label: {
                            HStack(spacing: 5) {
                                if isTesting {
                                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                                } else {
                                    Image(systemName: "bolt.horizontal.circle")
                                }
                                Text(isTesting ? "Testing…" : "Test Connection")
                            }
                            .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isTesting)

                        if let msg {
                            Text(msg)
                                .font(.system(size: 10.5))
                                .foregroundStyle(ok ? .green : .red)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(14)
            }
        }
        .onAppear {
            endpointParts = EndpointURLParts.parse(instance.endpointURL, defaultScheme: .http, defaultPort: "8000", defaultPath: "")
            sshParts = SSHTargetParts.parse(instance.sshTarget, defaultUser: "root")
        }
        .onChange(of: endpointParts) { _, _ in syncPartsToInstance() }
        .onChange(of: sshParts) { _, _ in syncPartsToInstance() }
    }

    private func syncPartsToInstance() {
        if instance.mode == .httpEndpoint {
            instance.endpointURL = endpointParts.composedURLString(includePath: false)
        } else if instance.mode == .sshDocker {
            instance.sshTarget = sshParts.composedTarget()
        }
    }
}

private struct HandBrakeInstanceEditor: View {
    @Bindable var viewModel: HUDViewModel
    @Binding var instance: HandBrakeInstanceConfig
    let onBack: () -> Void
    let onDelete: () -> Void

    @ViewState private var endpointParts = EndpointURLParts(scheme: .http, host: "", port: "5800", path: "/status")
    @ViewState private var sshParts = SSHTargetParts(user: "root", host: "")
    @ViewState private var showAdvanced = false

    var body: some View {
        let apiKeyBinding = Binding<String>(
            get: { viewModel.handBrakeAPIKeys[instance.id] ?? "" },
            set: { viewModel.handBrakeAPIKeys[instance.id] = $0 }
        )

        return VStack(alignment: .leading, spacing: 12) {
            SettingsDrillBackBar(backTitle: "HandBrake Servers", currentTitle: instance.displayName, onBack: onBack) {
                Button(role: .destructive, action: onDelete) {
                    Label("Delete", systemImage: "trash")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            SettingsGroupedContainer {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text("Label")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        TextField("e.g. Movies or TV Shows", text: $instance.name)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        Toggle("Enabled", isOn: $instance.enabled)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }

                    Picker("Source Mode", selection: $instance.mode) {
                        ForEach(HandBrakeSourceMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch instance.mode {
                    case .sshDocker:
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("SSH User").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("root", text: $sshParts.user)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 90)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("SSH Host / IP").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("192.168.1.50", text: $sshParts.host)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Docker Container").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("handbrake-movies", text: $instance.dockerContainerName)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 130)
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Web GUI URL (optional — e.g. http://host:5801 for a 2nd container)")
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                            TextField("Auto: http://<ssh-host>:5800", text: $instance.webGUIURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }

                        DisclosureGroup("Advanced SSH Options", isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("SSH Port").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                        TextField("22", value: $instance.sshPort, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .frame(width: 72)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("SSH Identity Key (optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                        TextField("~/.ssh/id_ed25519", text: $instance.sshIdentityFile)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                    }
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Remote Log Path Override (optional — leave blank for docker logs)")
                                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    TextField("/var/log/handbrake.log", text: $instance.remoteLogPath)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                            }
                            .padding(.top, 6)
                        }
                        .font(.system(size: 11, weight: .medium))

                    case .httpEndpoint:
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Host / IP").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("192.168.1.50", text: $endpointParts.host)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Port").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("5800", text: $endpointParts.port)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 68)
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("API Key (Keychain, optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            SecureField("Optional API key", text: apiKeyBinding)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }

                        DisclosureGroup("Advanced HTTP Options", isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 8) {
                                Picker("Protocol", selection: $endpointParts.scheme) {
                                    ForEach(URLSchemeOption.allCases) { opt in
                                        Text(opt.rawValue.uppercased()).tag(opt)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 160)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Status Path").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    TextField("/status", text: $endpointParts.path)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }

                                Toggle("Allow self-signed TLS certificate", isOn: $instance.allowSelfSignedCerts)
                                    .font(.system(size: 11.5))
                                    .toggleStyle(.switch)
                                    .controlSize(.mini)
                            }
                            .padding(.top, 6)
                        }
                        .font(.system(size: 11, weight: .medium))

                    case .logFile:
                        HStack(spacing: 6) {
                            TextField("/Volumes/media/handbrake.log", text: $instance.logPath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                            Button("Browse…") {
                                if let path = pickFilePath() {
                                    instance.logPath = path
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Web GUI URL (optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            TextField("http://192.168.1.50:5800", text: $instance.webGUIURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }
                    }

                    Divider()

                    Toggle("Notify when encode completes", isOn: $instance.notifyOnCompletion)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    let isTesting = viewModel.testingInstanceIDs.contains(instance.id)
                    let msg = viewModel.instanceTestMessages[instance.id]
                    let ok = viewModel.instanceTestSucceeded[instance.id] == true

                    HStack(spacing: 8) {
                        Button {
                            syncPartsToInstance()
                            Task { await viewModel.testHandBrakeInstance(instance) }
                        } label: {
                            HStack(spacing: 5) {
                                if isTesting {
                                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                                } else {
                                    Image(systemName: "bolt.horizontal.circle")
                                }
                                Text(isTesting ? "Testing…" : "Test Connection")
                            }
                            .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isTesting)

                        if let msg {
                            Text(msg)
                                .font(.system(size: 10.5))
                                .foregroundStyle(ok ? .green : .red)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(14)
            }
        }
        .onAppear {
            endpointParts = EndpointURLParts.parse(instance.endpointURL, defaultScheme: .http, defaultPort: "5800", defaultPath: "/status")
            sshParts = SSHTargetParts.parse(instance.sshTarget, defaultUser: "root")
        }
        .onChange(of: endpointParts) { _, _ in syncPartsToInstance() }
        .onChange(of: sshParts) { _, _ in syncPartsToInstance() }
    }

    private func syncPartsToInstance() {
        if instance.mode == .httpEndpoint {
            instance.endpointURL = endpointParts.composedURLString(includePath: true)
        } else if instance.mode == .sshDocker {
            instance.sshTarget = sshParts.composedTarget()
        }
    }
}

// MARK: - Multiple Folder Backup Profiles Drill-Down Settings

enum BackupSettingsRoute: Equatable {
    case list
    case edit(UUID)
}

struct BackupProfilesSettingsView: View {
    @Bindable var viewModel: HUDViewModel
    let resetTrigger: Int

    @ViewState private var route: BackupSettingsRoute = .list

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch route {
            case .list:
                listView
            case .edit(let id):
                editorView(id: id)
            }
        }
        .onChange(of: resetTrigger) { _, _ in
            route = .list
        }
    }

    private var listView: some View {
        let palette = viewModel.themePalette
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Folder Backup Profiles")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("Configure one or more independent one-way rsync backups, schedules, and exclusion lists.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    let created = viewModel.addBackupProfile()
                    withAnimation(.snappy(duration: 0.2)) { route = .edit(created.id) }
                } label: {
                    Label("Add Profile", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.backupAccent)
                .controlSize(.small)
            }

            SettingsGroupedContainer {
                HStack {
                    Text("Show Folder Backup Module in HUD")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Toggle("", isOn: $viewModel.settings.showBackupModule)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }

            if viewModel.settings.backupProfiles.isEmpty {
                SettingsGroupedContainer {
                    VStack(spacing: 8) {
                        Text("No Backup Profiles Configured")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Add a profile to back up a local folder over SSH or mounted SMB (strictly one-way, no --delete).")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Add Backup Profile") {
                            let created = viewModel.addBackupProfile()
                            withAnimation(.snappy(duration: 0.2)) { route = .edit(created.id) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.backupAccent)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(18)
                }
            } else {
                SettingsGroupedContainer {
                    ForEach(Array(viewModel.settings.backupProfiles.enumerated()), id: \.element.id) { idx, profile in
                        if idx > 0 { Divider().padding(.leading, 46) }
                        let subtitle: String = {
                            if !profile.config.isConfigured {
                                return "Not configured yet"
                            }
                            let src = shortHomePath(profile.config.sourcePath)
                            return "\(src) → \(profile.config.destinationTarget)"
                        }()
                        let statusText: String = {
                            if !profile.enabled { return "Disabled" }
                            if !profile.config.isConfigured { return "Setup" }
                            return profile.config.schedule.isEnabled ? profile.config.schedule.summaryText : "Manual"
                        }()

                        SettingsDrillRow(
                            title: profile.displayName,
                            subtitle: subtitle,
                            systemImage: "arrow.up.forward.app.fill",
                            iconColor: palette.backupAccent,
                            trailingStatus: statusText,
                            trailingStatusColor: profile.enabled ? (profile.config.isConfigured ? .secondary : .orange) : .secondary
                        ) {
                            withAnimation(.snappy(duration: 0.2)) { route = .edit(profile.id) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func editorView(id: UUID) -> some View {
        if let idx = viewModel.settings.backupProfiles.firstIndex(where: { $0.id == id }) {
            BackupProfileEditor(
                viewModel: viewModel,
                profile: $viewModel.settings.backupProfiles[idx],
                canDelete: viewModel.settings.backupProfiles.count > 1,
                onBack: { withAnimation(.snappy(duration: 0.2)) { route = .list } },
                onDuplicate: {
                    let copy = viewModel.addBackupProfile(duplicating: viewModel.settings.backupProfiles[idx])
                    withAnimation(.snappy(duration: 0.2)) { route = .edit(copy.id) }
                },
                onDelete: {
                    viewModel.deleteBackupProfile(id: id)
                    withAnimation(.snappy(duration: 0.2)) { route = .list }
                }
            )
        } else {
            listView
        }
    }

    private func shortHomePath(_ raw: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if raw.hasPrefix(home) { return "~" + raw.dropFirst(home.count) }
        return raw
    }
}

private struct BackupProfileEditor: View {
    @Bindable var viewModel: HUDViewModel
    @Binding var profile: BackupProfileConfig
    let canDelete: Bool
    let onBack: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    @ViewState private var sshParts = SSHBackupTargetParts(user: "root", host: "", remotePath: "/mnt/backups/")
    @ViewState private var newExcludePattern = ""
    @ViewState private var showAdvanced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsDrillBackBar(backTitle: "Folder Backup", currentTitle: profile.displayName, onBack: onBack) {
                HStack(spacing: 6) {
                    Button(action: onDuplicate) {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if canDelete {
                        Button(role: .destructive, action: onDelete) {
                            Label("Delete", systemImage: "trash")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            // Profile Identity & Paths
            SettingsGroupedContainer {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text("Profile Name")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        TextField("e.g. Home Folder, Photos", text: $profile.name)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        Toggle("Enabled", isOn: $profile.enabled)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Local Source Folder").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            TextField("~/Documents or ~", text: $profile.config.sourcePath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                            Button("Choose…") {
                                if let path = pickFolderPath() {
                                    profile.config.sourcePath = path
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    Picker("Destination Type", selection: $profile.config.targetType) {
                        ForEach(OffloadTargetType.allCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)

                    if profile.config.targetType == .ssh {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("SSH User").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("root", text: $sshParts.user)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(width: 86)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("SSH Host / IP").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("192.168.1.5", text: $sshParts.host)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Remote Destination Path").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            TextField("/mnt/backups/macbook/", text: $sshParts.remotePath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }

                        Toggle("Enable Companion SMB Share button in Finder", isOn: $profile.config.sshMountSMBEnabled)
                            .font(.system(size: 11.5))
                            .toggleStyle(.switch)
                            .controlSize(.mini)

                        if profile.config.sshMountSMBEnabled {
                            TextField("smb://user@192.168.1.5/Backups/MacBook", text: $profile.config.sshSMBShareURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                        }

                        DisclosureGroup("Advanced SSH / rsync Options", isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("SSH Port").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                        TextField("22", value: $profile.config.sshPort, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .frame(width: 72)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("SSH Identity Key (optional)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                        TextField("~/.ssh/id_ed25519", text: $profile.config.sshIdentityFile)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11.5, design: .monospaced))
                                    }
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("rsync Binary Path").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                    TextField("/usr/bin/rsync", text: $profile.config.rsyncBinaryPath)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                            }
                            .padding(.top, 6)
                        }
                        .font(.system(size: 11, weight: .medium))
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Mounted SMB Destination Folder").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                TextField("/Volumes/Backups/MacBook/", text: $profile.config.destinationTarget)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                Button("Choose…") {
                                    if let path = pickFolderPath() {
                                        profile.config.destinationTarget = path
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    // Live safe command preview
                    Text(viewModel.rsyncCommandPreview(for: profile.id))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .textSelection(.enabled)
                }
                .padding(14)
            }

            // Automatic Schedule Card
            SettingsGroupedContainer {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "clock.arrow.2.circlepath")
                            .foregroundStyle(viewModel.themePalette.backupAccent)
                        Text("Automatic Schedule")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Text(profile.config.schedule.summaryText)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Picker("Frequency", selection: $profile.config.schedule.frequency) {
                        ForEach(BackupScheduleFrequency.allCases) { freq in
                            Text(freq.displayName).tag(freq)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: profile.config.schedule.frequency) { _, _ in
                        viewModel.markBackupScheduleModified(profileID: profile.id)
                    }

                    if profile.config.schedule.isEnabled {
                        HStack(spacing: 12) {
                            if profile.config.schedule.frequency == .weekly {
                                Picker("Day", selection: $profile.config.schedule.weekday) {
                                    ForEach(BackupScheduleConfig.weekdayNames, id: \.value) { day in
                                        Text(day.full).tag(day.value)
                                    }
                                }
                                .frame(width: 150)
                            }

                            if profile.config.schedule.frequency != .hourly {
                                Picker("Hour", selection: $profile.config.schedule.hour) {
                                    ForEach(0..<24, id: \.self) { h in
                                        let period = h >= 12 ? "PM" : "AM"
                                        let disp = h % 12 == 0 ? 12 : h % 12
                                        Text("\(disp) \(period)").tag(h)
                                    }
                                }
                                .frame(width: 105)
                            }

                            Picker("Minute", selection: $profile.config.schedule.minute) {
                                ForEach([0, 15, 30, 45], id: \.self) { m in
                                    Text(String(format: ":%02d", m)).tag(m)
                                }
                            }
                            .frame(width: 90)
                        }

                        Toggle("Catch up on missed scheduled backup after Mac wakes or launches", isOn: $profile.config.schedule.runMissedOnWakeOrLaunch)
                            .font(.system(size: 11.5))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .onChange(of: profile.config.schedule.runMissedOnWakeOrLaunch) { _, _ in
                                viewModel.markBackupScheduleModified(profileID: profile.id)
                            }
                    }

                    Divider()

                    Toggle("Notify when this backup finishes", isOn: $profile.notifyOnCompletion)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Toggle("Notify when catching up on a missed backup", isOn: $profile.notifyOnMissedCatchUp)
                        .font(.system(size: 11.5))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                .padding(14)
            }

            // Exclusions Card
            SettingsGroupedContainer {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Image(systemName: "eye.slash")
                            .foregroundStyle(.secondary)
                        Text("Excluded Paths & Patterns (\(profile.config.excludePatterns.count))")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Button("+ macOS Home Defaults") {
                            viewModel.addMacOSHomeDefaultExcludes(profileID: profile.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    HStack(spacing: 6) {
                        TextField("e.g. /Library/Caches/ or *.tmp", text: $newExcludePattern)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                            .onSubmit { addCustomExclude() }
                        Button("Add") { addCustomExclude() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(newExcludePattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if !profile.config.excludePatterns.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(profile.config.excludePatterns, id: \.self) { pattern in
                                HStack(spacing: 4) {
                                    Text(pattern)
                                        .font(.system(size: 10, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 2)
                                    Button {
                                        viewModel.removeBackupExcludePattern(pattern, profileID: profile.id)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
        .onAppear {
            if profile.config.targetType == .ssh {
                sshParts = SSHBackupTargetParts.parse(
                    profile.config.destinationTarget,
                    defaultUser: "root",
                    defaultRemotePath: "/mnt/backups/"
                )
            }
        }
        .onChange(of: sshParts) { _, _ in
            if profile.config.targetType == .ssh {
                profile.config.destinationTarget = sshParts.composedTarget()
            }
        }
    }

    private func addCustomExclude() {
        let trimmed = newExcludePattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        viewModel.addBackupExcludePatterns([trimmed], profileID: profile.id, retryAfter: false)
        newExcludePattern = ""
    }
}

// MARK: - NSOpenPanel Helpers

@MainActor
private func pickFilePath() -> String? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    return panel.runModal() == .OK ? panel.url?.path : nil
}

@MainActor
private func pickFolderPath() -> String? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    return panel.runModal() == .OK ? panel.url?.path : nil
}
