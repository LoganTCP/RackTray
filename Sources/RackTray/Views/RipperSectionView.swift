import RackTrayCore
import SwiftUI

public struct RipperSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.themePalette
        return GlassCard(tint: palette.cardTint) {
            MediaWorkerContentView(
                title: viewModel.settings.handBrake.enabled ? "ARM Ripper" : "Disc Ripper",
                systemImage: "opticaldisc",
                tint: viewModel.settings.handBrake.enabled ? palette.armAccent : palette.handBrakeAccent,
                isRefreshing: viewModel.isRefreshingRipper,
                isOffline: viewModel.isRipperOffline,
                snapshot: viewModel.ripperSnapshot,
                error: viewModel.ripperError,
                offlineTitle: viewModel.settings.handBrake.enabled ? "ARM Ripper Offline" : "Disc Ripper Offline",
                idleMessage: "Drive idle — waiting for next disc",
                unconfiguredTitle: viewModel.settings.handBrake.enabled ? "Configure ARM Ripper" : "Monitor ARM or HandBrake",
                unconfiguredSubtitle: viewModel.settings.handBrake.enabled
                    ? "Point to your ARM host endpoint or log file."
                    : "Set an ARM JSON endpoint or log file path to track rips.",
                webGUIHelp: "Open ARM Web GUI",
                onOpenWebGUI: viewModel.settings.armWebGUIURL != nil ? { viewModel.openARMWebGUI() } : nil,
                onRetry: { Task { await viewModel.refreshRipper() } },
                onSetupTap: { viewModel.openSettings(section: .media) }
            )
        }
    }
}

/// Standalone visual card for a separate HandBrake server (e.g. Docker container on Proxmox).
public struct HandBrakeSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.themePalette
        return GlassCard(tint: palette.cardTint) {
            MediaWorkerContentView(
                title: "HandBrake Server",
                systemImage: "film.stack",
                tint: palette.handBrakeAccent,
                isRefreshing: viewModel.isRefreshingHandBrake,
                isOffline: viewModel.isHandBrakeOffline,
                snapshot: viewModel.handBrakeSnapshot,
                error: viewModel.handBrakeError,
                offlineTitle: "HandBrake Server Offline",
                idleMessage: "Encoder idle — queue empty",
                unconfiguredTitle: "Configure HandBrake Server",
                unconfiguredSubtitle: "Connect via SSH/Docker, HTTP endpoint, or log file.",
                webGUIHelp: "Open HandBrake Web GUI",
                onOpenWebGUI: viewModel.settings.handBrakeWebGUIURL != nil ? { viewModel.openHandBrakeWebGUI() } : nil,
                onRetry: { Task { await viewModel.refreshHandBrake() } },
                onSetupTap: { viewModel.openSettings(section: .media) }
            )
        }
    }
}

private struct MediaWorkerContentView: View {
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
                        jobCard(job)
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

    private func jobCard(_ job: RipJob) -> some View {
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
                    Text(job.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if let discType = job.discType {
                        Text(discType)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                StatusPill(
                    label: job.stage.displayLabel,
                    color: stageColor,
                    isPulsing: job.stage.isActive
                )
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
