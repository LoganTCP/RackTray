import RackTrayCore
import SwiftUI

public struct RipperSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 9) {
                if viewModel.settings.handBrake.enabled {
                    // Split pipeline: dedicated ARM (e.g. Raspberry Pi) + dedicated HandBrake (e.g. Proxmox Docker)
                    pipelineSubSection(
                        title: "ARM Ripper",
                        systemImage: "opticaldisc",
                        tint: .cyan,
                        isRefreshing: viewModel.isRefreshingRipper,
                        snapshot: viewModel.ripperSnapshot,
                        error: viewModel.ripperError,
                        idleMessage: "Drive idle — waiting for next disc",
                        unconfiguredTitle: "Configure ARM Ripper",
                        unconfiguredSubtitle: "Point to your ARM host endpoint or log file."
                    )

                    Divider()
                        .opacity(0.35)

                    pipelineSubSection(
                        title: "HandBrake Server",
                        systemImage: "film.stack",
                        tint: .indigo,
                        isRefreshing: viewModel.isRefreshingHandBrake,
                        snapshot: viewModel.handBrakeSnapshot,
                        error: viewModel.handBrakeError,
                        idleMessage: "Encoder idle — queue empty",
                        unconfiguredTitle: "Configure HandBrake Server",
                        unconfiguredSubtitle: "Connect via SSH/Docker, HTTP endpoint, or log file."
                    )
                } else {
                    // Single combined ARM + HandBrake server
                    pipelineSubSection(
                        title: "Disc Ripper",
                        systemImage: "opticaldisc",
                        tint: .indigo,
                        isRefreshing: viewModel.isRefreshingRipper,
                        snapshot: viewModel.ripperSnapshot,
                        error: viewModel.ripperError,
                        idleMessage: "Drive idle — waiting for next disc",
                        unconfiguredTitle: "Monitor ARM or HandBrake",
                        unconfiguredSubtitle: "Set an ARM JSON endpoint or log file path to track rips."
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func pipelineSubSection(
        title: String,
        systemImage: String,
        tint: Color,
        isRefreshing: Bool,
        snapshot: RipperSnapshot?,
        error: String?,
        idleMessage: String,
        unconfiguredTitle: String,
        unconfiguredSubtitle: String
    ) -> some View {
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
                } else if let source = snapshot?.sourceDescription {
                    Text(source)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if let snapshot {
                if let job = snapshot.primaryJob {
                    jobCard(job)
                } else {
                    idleRow(idleMessage)
                }
            } else if let error {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            } else {
                unconfiguredRow(title: unconfiguredTitle, subtitle: unconfiguredSubtitle)
            }
        }
    }

    private func jobCard(_ job: RipJob) -> some View {
        let stageColor: Color = switch job.stage {
        case .transcoding: .indigo
        case .ripping: .cyan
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

    private func idleRow(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private func unconfiguredRow(title: String, subtitle: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Setup") {
                viewModel.activeTab = .settings
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}
