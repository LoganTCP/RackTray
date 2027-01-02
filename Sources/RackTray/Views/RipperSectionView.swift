import RackTrayCore
import SwiftUI

public struct RipperSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.themePalette
        let instances = viewModel.settings.enabledARMInstances
        let tint = viewModel.settings.hasAnyEnabledHandBrake ? palette.armAccent : palette.handBrakeAccent

        return GlassCard(tint: palette.cardTint) {
            if instances.count <= 1 {
                let inst = instances.first
                let snap = inst.flatMap { viewModel.armSnapshots[$0.id] }
                let err = inst.flatMap { viewModel.armErrors[$0.id] }
                let isOff = inst.map { viewModel.isProfileOffline($0.id, in: viewModel.armErrors) } ?? false
                let isRef = inst.map { viewModel.refreshingARMIDs.contains($0.id) } ?? false

                SingleMediaWorkerView(
                    title: inst?.displayName ?? (viewModel.settings.hasAnyEnabledHandBrake ? "ARM Ripper" : "Disc Ripper"),
                    systemImage: "opticaldisc",
                    tint: tint,
                    isRefreshing: isRef,
                    isOffline: isOff,
                    snapshot: snap,
                    error: err,
                    offlineTitle: "\(inst?.displayName ?? "ARM Ripper") Offline",
                    idleMessage: "Drive idle — waiting for next disc",
                    unconfiguredTitle: viewModel.settings.hasAnyEnabledHandBrake ? "Configure ARM Ripper" : "Monitor ARM or HandBrake",
                    unconfiguredSubtitle: "Point to your ARM host endpoint or log file.",
                    webGUIHelp: "Open ARM Web GUI",
                    onOpenWebGUI: inst?.resolvedWebGUIURL != nil ? { viewModel.openARMWebGUI(instance: inst) } : nil,
                    onRetry: {
                        if let inst {
                            Task { await viewModel.refreshARMInstance(inst) }
                        } else {
                            Task { await viewModel.refreshRipper() }
                        }
                    },
                    onSetupTap: { viewModel.openSettings(section: .media) }
                )
            } else {
                multiARMContent(instances: instances, tint: tint)
            }
        }
    }

    private func multiARMContent(instances: [ARMInstanceConfig], tint: Color) -> some View {
        let activeCount = instances.filter { inst in
            !viewModel.isProfileOffline(inst.id, in: viewModel.armErrors) &&
            viewModel.armSnapshots[inst.id]?.primaryJob?.stage.isActive == true
        }.count

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "opticaldisc")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text("ARM Rippers")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("(\(instances.count))")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                if viewModel.isRefreshingRipper {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.8)
                } else if activeCount > 0 {
                    Text("\(activeCount) active")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                } else if viewModel.isRipperOffline {
                    Text("OFFLINE")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.15), in: Capsule())
                }
            }

            VStack(spacing: 6) {
                ForEach(instances) { inst in
                    MediaInstanceSubRow(
                        name: inst.displayName,
                        snapshot: viewModel.armSnapshots[inst.id],
                        error: viewModel.armErrors[inst.id],
                        isOffline: viewModel.isProfileOffline(inst.id, in: viewModel.armErrors),
                        isConfigured: inst.isConfigured || viewModel.settings.demoModeEnabled,
                        idleText: "Drive idle",
                        webGUIHelp: "Open \(inst.displayName) Web GUI",
                        onOpenWebGUI: inst.resolvedWebGUIURL != nil ? { viewModel.openARMWebGUI(instance: inst) } : nil,
                        onRetry: { Task { await viewModel.refreshARMInstance(inst) } },
                        onSetupTap: { viewModel.openSettings(section: .media) }
                    )
                }
            }
        }
    }
}

/// Standalone visual card for dedicated HandBrake server(s) (including multiple Docker containers on one SSH host).
public struct HandBrakeSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.themePalette
        let instances = viewModel.settings.enabledHandBrakeInstances

        return GlassCard(tint: palette.cardTint) {
            if instances.count <= 1 {
                let inst = instances.first
                let snap = inst.flatMap { viewModel.handBrakeSnapshots[$0.id] }
                let err = inst.flatMap { viewModel.handBrakeErrors[$0.id] }
                let isOff = inst.map { viewModel.isProfileOffline($0.id, in: viewModel.handBrakeErrors) } ?? false
                let isRef = inst.map { viewModel.refreshingHandBrakeIDs.contains($0.id) } ?? false

                SingleMediaWorkerView(
                    title: inst?.displayName ?? "HandBrake Server",
                    systemImage: "film.stack",
                    tint: palette.handBrakeAccent,
                    isRefreshing: isRef,
                    isOffline: isOff,
                    snapshot: snap,
                    error: err,
                    offlineTitle: "\(inst?.displayName ?? "HandBrake Server") Offline",
                    idleMessage: "Encoder idle — queue empty",
                    unconfiguredTitle: "Configure HandBrake Server",
                    unconfiguredSubtitle: "Connect via SSH/Docker, HTTP endpoint, or log file.",
                    webGUIHelp: "Open HandBrake Web GUI",
                    onOpenWebGUI: inst?.resolvedWebGUIURL != nil ? { viewModel.openHandBrakeWebGUI(instance: inst) } : nil,
                    onRetry: {
                        if let inst {
                            Task { await viewModel.refreshHandBrakeInstance(inst) }
                        } else {
                            Task { await viewModel.refreshHandBrake() }
                        }
                    },
                    onSetupTap: { viewModel.openSettings(section: .media) }
                )
            } else {
                multiHandBrakeContent(instances: instances, tint: palette.handBrakeAccent)
            }
        }
    }

    private func multiHandBrakeContent(instances: [HandBrakeInstanceConfig], tint: Color) -> some View {
        let activeCount = instances.filter { inst in
            !viewModel.isProfileOffline(inst.id, in: viewModel.handBrakeErrors) &&
            viewModel.handBrakeSnapshots[inst.id]?.primaryJob?.stage.isActive == true
        }.count

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "film.stack")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text("HandBrake")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("(\(instances.count))")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                if viewModel.isRefreshingHandBrake {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.8)
                } else if activeCount > 0 {
                    Text("\(activeCount) encoding")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                } else if viewModel.isHandBrakeOffline {
                    Text("OFFLINE")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.15), in: Capsule())
                }
            }

            VStack(spacing: 6) {
                ForEach(instances) { inst in
                    MediaInstanceSubRow(
                        name: inst.displayName,
                        snapshot: viewModel.handBrakeSnapshots[inst.id],
                        error: viewModel.handBrakeErrors[inst.id],
                        isOffline: viewModel.isProfileOffline(inst.id, in: viewModel.handBrakeErrors),
                        isConfigured: inst.isConfigured || viewModel.settings.demoModeEnabled,
                        idleText: "Encoder idle",
                        webGUIHelp: "Open \(inst.displayName) Web GUI",
                        onOpenWebGUI: inst.resolvedWebGUIURL != nil ? { viewModel.openHandBrakeWebGUI(instance: inst) } : nil,
                        onRetry: { Task { await viewModel.refreshHandBrakeInstance(inst) } },
                        onSetupTap: { viewModel.openSettings(section: .media) }
                    )
                }
            }
        }
    }
}

// MARK: - Shared Single & Compact Multi-Instance Renderers

private struct SingleMediaWorkerView: View {
    let title: String
    let systemImage: String
    let tint: Color
    let isRefreshing: Bool
    let isOffline: Bool
    let snapshot: RipperSnapshot?
    let error: String?
    let offlineTitle: String
    let idleMessage: String
    let unconfiguredTitle: String
    let unconfiguredSubtitle: String
    let webGUIHelp: String
    let onOpenWebGUI: (() -> Void)?
    let onRetry: () -> Void
    let onSetupTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                if isRefreshing {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.8)
                } else if isOffline {
                    Text("OFFLINE")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.15), in: Capsule())
                } else if let source = snapshot?.sourceDescription {
                    Text(source)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let onOpenWebGUI {
                    Button(action: onOpenWebGUI) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(webGUIHelp)
                }
            }

            if let snapshot {
                OfflineModuleOverlay(
                    isOffline: isOffline,
                    errorMessage: error,
                    lastUpdated: snapshot.checkedAt,
                    onRetry: onRetry
                ) {
                    if let job = snapshot.primaryJob {
                        RipJobDetailCard(job: job, instanceLabel: nil, onOpenWebGUI: nil, webGUIHelp: "")
                    } else {
                        idleRow
                    }
                }
            } else if let error {
                OfflineModuleInlineBanner(
                    title: offlineTitle,
                    errorMessage: error,
                    onRetry: onRetry
                )
            } else {
                unconfiguredRow
            }
        }
    }

    private var idleRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .foregroundStyle(.secondary)
            Text(idleMessage)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private var unconfiguredRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(unconfiguredTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(unconfiguredSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Setup", action: onSetupTap)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}

private struct MediaInstanceSubRow: View {
    let name: String
    let snapshot: RipperSnapshot?
    let error: String?
    let isOffline: Bool
    let isConfigured: Bool
    let idleText: String
    let webGUIHelp: String
    let onOpenWebGUI: (() -> Void)?
    let onRetry: () -> Void
    let onSetupTap: () -> Void

    var body: some View {
        if let snapshot {
            OfflineModuleOverlay(
                isOffline: isOffline,
                errorMessage: error,
                lastUpdated: snapshot.checkedAt,
                onRetry: onRetry
            ) {
                if let job = snapshot.primaryJob {
                    RipJobDetailCard(
                        job: job,
                        instanceLabel: name,
                        onOpenWebGUI: onOpenWebGUI,
                        webGUIHelp: webGUIHelp
                    )
                } else {
                    compactIdleSubRow
                }
            }
        } else if let error {
            OfflineModuleInlineBanner(
                title: "\(name) Offline",
                errorMessage: error,
                onRetry: onRetry
            )
        } else if !isConfigured {
            HStack(spacing: 6) {
                Text(name)
                    .font(.system(size: 11, weight: .semibold))
                Text("· Not configured")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Setup", action: onSetupTap)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
            .padding(8)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            compactIdleSubRow
        }
    }

    private var compactIdleSubRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(name)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Text("· \(idleText)")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let onOpenWebGUI {
                Button(action: onOpenWebGUI) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(webGUIHelp)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct RipJobDetailCard: View {
    let job: RipJob
    let instanceLabel: String?
    let onOpenWebGUI: (() -> Void)?
    let webGUIHelp: String

    var body: some View {
        let stageColor: Color = switch job.stage {
        case .transcoding, .encoding: .indigo
        case .ripping: .cyan
        case .tagging: .teal
        case .identifying, .waiting: .blue
        case .completed: .green
        case .failed: .red
        case .idle: .secondary
        }

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if let instanceLabel {
                            Text(instanceLabel)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text("·")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }
                        Text(job.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    if let discType = job.discType {
                        Text(discType)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                StatusPill(
                    label: job.stage.displayLabel,
                    color: stageColor,
                    isPulsing: job.stage.isActive
                )
                if let onOpenWebGUI {
                    Button(action: onOpenWebGUI) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(webGUIHelp)
                }
            }

            if let pct = job.progressPercent {
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView(value: pct / 100.0)
                        .progressViewStyle(.linear)
                        .tint(stageColor)

                    HStack(spacing: 8) {
                        Text(String(format: "%.1f%%", pct))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.primary)

                        if let fps = job.fps {
                            Text(String(format: "%.1f fps", fps))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let eta = job.eta {
                            Text("ETA \(eta)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else if job.stage.isActive {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(stageColor)
            }

            if let detail = job.detailLine, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(8)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
