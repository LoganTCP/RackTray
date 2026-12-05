import RackTrayCore
import SwiftUI

public struct OffloadSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let accent = viewModel.themePalette.backupAccent
        return GlassCard(tint: viewModel.themePalette.cardTint) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.forward.app.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("Folder Backup")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text("One-Way · No --delete")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.14), in: Capsule())
                }

                if viewModel.settings.offload.isConfigured {
                    configuredContent
                } else {
                    unconfiguredRow
                }
            }
        }
    }

    private var configuredContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(shortPath(viewModel.settings.offload.sourcePath))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.head)

                    HStack(spacing: 4) {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text(viewModel.settings.offload.targetType.displayName.uppercased())
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                        Text(shortPath(viewModel.settings.offload.destinationTarget))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Spacer(minLength: 4)

                if viewModel.offloadState.isRunning {
                    Button(role: .destructive) {
                        viewModel.cancelOffload()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        viewModel.startOffload()
                    } label: {
                        Label("Back Up", systemImage: "paperplane.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(viewModel.themePalette.backupAccent)
                    .controlSize(.small)
                }
            }

            stateView
        }
    }

    @ViewBuilder
    private var stateView: some View {
        switch viewModel.offloadState {
        case .idle:
            EmptyView()

        case .running(let progress):
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                    Text(progress.currentFile ?? "Scanning files…")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if let rate = progress.transferRate {
                        Text(rate)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.teal)
                    }
                }

                if let pct = progress.filePercent {
                    ProgressView(value: pct / 100.0)
                        .progressViewStyle(.linear)
                        .tint(.teal)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(.teal)
                }

                HStack {
                    Text("\(progress.filesTransferredCount) transferred")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let bytes = progress.transferredBytesText {
                        Text("· \(bytes)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let eta = progress.eta {
                        Text("ETA \(eta)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if !progress.recentLines.isEmpty {
                        Button(viewModel.showRsyncLog ? "Hide Log" : "Log") {
                            withAnimation(.snappy(duration: 0.2)) {
                                viewModel.showRsyncLog.toggle()
                            }
                        }
                        .font(.system(size: 10, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(.teal)
                    }
                }

                if viewModel.showRsyncLog && !progress.recentLines.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(progress.recentLines.suffix(12).enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 84)
                    .padding(6)
                    .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
            .padding(8)
            .background(.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

        case .succeeded(let summary, let completedAt, _):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 11))
                Text(summary)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                Text(completedAt, style: .time)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(7)
            .background(.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .cancelled(let at):
            HStack(spacing: 6) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 11))
                Text("Transfer cancelled")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(at, style: .time)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

        case .failed(let message, _):
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.system(size: 11))
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .lineLimit(3)
                Spacer()
            }
            .padding(7)
            .background(.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var unconfiguredRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Configure One-Way Folder Backup")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("Pick a local folder and SSH or SMB destination in Settings.")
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

    private func shortPath(_ raw: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if raw.hasPrefix(home) {
            return "~" + raw.dropFirst(home.count)
        }
        return raw
    }
}
