import ProxmonCore
import SwiftUI

public struct RipperSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.indigo)
                    Text("Disc Ripper")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if viewModel.isRefreshingRipper {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.8)
                    } else if let source = viewModel.ripperSnapshot?.sourceDescription {
                        Text(source)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if let snapshot = viewModel.ripperSnapshot {
                    if let job = snapshot.primaryJob {
                        jobCard(job)
                    } else {
                        idleRow
                    }
                } else if let error = viewModel.ripperError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                } else {
                    unconfiguredRow
                }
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

    private var idleRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .foregroundStyle(.secondary)
            Text("Drive idle — waiting for next disc")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private var unconfiguredRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Monitor ARM or HandBrake")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("Set an ARM JSON endpoint or log file path to track rips.")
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
