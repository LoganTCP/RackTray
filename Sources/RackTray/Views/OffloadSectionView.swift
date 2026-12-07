import RackTrayCore
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

public struct OffloadSectionView: View {
    @Bindable var viewModel: HUDViewModel
    @ViewState private var showTroubleDetails = false
    @ViewState private var showErrorLog = false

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

                    if viewModel.settings.offload.schedule.isEnabled {
                        HStack(spacing: 3) {
                            Image(systemName: "clock.arrow.2.circlepath")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text(viewModel.settings.offload.schedule.summaryText)
                                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.primary.opacity(0.07), in: Capsule())
                        .help("Automatic scheduled backup")
                    }

                    Text("One-Way · No --delete")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.14), in: Capsule())

                    if viewModel.settings.offload.isConfigured {
                        Button {
                            viewModel.openBackupSourceInFinder()
                        } label: {
                            Image(systemName: "folder")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Open Local Source Folder in Finder")

                        if canOpenDestinationInFinder {
                            Button {
                                viewModel.openBackupDestinationInFinder()
                            } label: {
                                Image(systemName: viewModel.settings.offload.targetType == .smb ? "externaldrive.fill" : "externaldrive.badge.wifi")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(
                                viewModel.settings.offload.targetType == .smb
                                    ? "Open SMB Destination Share in Finder"
                                    : "Mount & Open Companion SMB Share in Finder"
                            )
                        }
                    }
                }

                if viewModel.settings.offload.isConfigured {
                    configuredContent
                } else {
                    unconfiguredRow
                }
            }
        }
    }

    private var canOpenDestinationInFinder: Bool {
        switch viewModel.settings.offload.targetType {
        case .smb:
            return !viewModel.settings.offload.destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .ssh:
            return viewModel.settings.offload.resolvedSSHSMBURL != nil
        }
    }

    private var configuredContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Button {
                        viewModel.openBackupSourceInFinder()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(shortPath(viewModel.settings.offload.sourcePath))
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.head)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Click to open local source folder in Finder")

                    if canOpenDestinationInFinder {
                        Button {
                            viewModel.openBackupDestinationInFinder()
                        } label: {
                            destinationPathLabel
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(
                            viewModel.settings.offload.targetType == .smb
                                ? "Click to open SMB share in Finder"
                                : "Click to mount & open companion SMB share in Finder"
                        )
                    } else {
                        destinationPathLabel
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

            if let quickError = viewModel.backupQuickActionError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(quickError)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer()
                }
            }

            stateView
        }
    }

    private var destinationPathLabel: some View {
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

        case .succeeded(let summary, let completedAt, _, let skippedItems):
            if skippedItems.isEmpty {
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
            } else {
                let unexcluded = skippedItems.filter { !viewModel.isBackupPatternExcluded($0.pattern) }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                            .font(.system(size: 11))
                        Text(summary)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                        Text(completedAt, style: .time)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 6) {
                        if !unexcluded.isEmpty {
                            Button {
                                viewModel.addBackupExcludePatterns(unexcluded.map(\.pattern), retryAfter: false)
                            } label: {
                                Label("Exclude Skipped (\(unexcluded.count))", systemImage: "eye.slash")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        } else {
                            Label("All skipped paths excluded", systemImage: "checkmark")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button(showTroubleDetails ? "Hide Details" : "Details (\(skippedItems.count))") {
                            withAnimation(.snappy(duration: 0.2)) {
                                showTroubleDetails.toggle()
                            }
                        }
                        .font(.system(size: 10, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(.orange)
                    }

                    if showTroubleDetails {
                        troubleItemsList(skippedItems)
                    }
                }
                .padding(7)
                .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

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

        case .failed(let message, _, let troubleItems, let errorLog):
            let unexcluded = troubleItems.filter { !viewModel.isBackupPatternExcluded($0.pattern) }
            VStack(alignment: .leading, spacing: 6) {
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

                if !troubleItems.isEmpty || !errorLog.isEmpty {
                    HStack(spacing: 6) {
                        if !unexcluded.isEmpty {
                            Button {
                                viewModel.addBackupExcludePatterns(unexcluded.map(\.pattern), retryAfter: true)
                            } label: {
                                Label(
                                    unexcluded.count == 1 ? "Exclude & Retry" : "Exclude \(unexcluded.count) & Retry",
                                    systemImage: "arrow.clockwise"
                                )
                                .font(.system(size: 10, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .controlSize(.mini)

                            Button {
                                viewModel.addBackupExcludePatterns(unexcluded.map(\.pattern), retryAfter: false)
                            } label: {
                                Text("+ Exclude")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }

                        Spacer()

                        if !troubleItems.isEmpty {
                            Button(showTroubleDetails ? "Hide Paths" : "Paths (\(troubleItems.count))") {
                                withAnimation(.snappy(duration: 0.2)) {
                                    showTroubleDetails.toggle()
                                }
                            }
                            .font(.system(size: 10, weight: .medium))
                            .buttonStyle(.plain)
                            .foregroundStyle(.orange)
                        }

                        if !errorLog.isEmpty {
                            Button(showErrorLog ? "Hide Log" : "Log") {
                                withAnimation(.snappy(duration: 0.2)) {
                                    showErrorLog.toggle()
                                }
                            }
                            .font(.system(size: 10, weight: .medium))
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                if showTroubleDetails && !troubleItems.isEmpty {
                    troubleItemsList(troubleItems)
                }

                if showErrorLog && !errorLog.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(errorLog.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 88)
                    .padding(6)
                    .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
            .padding(7)
            .background(.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func troubleItemsList(_ items: [RsyncSkippedItem]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    let alreadyExcluded = viewModel.isBackupPatternExcluded(item.pattern)
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.pattern)
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(item.reason)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if alreadyExcluded {
                            Text("Excluded")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.green)
                        } else {
                            Button("+ Exclude") {
                                viewModel.addBackupExcludePatterns([item.pattern], retryAfter: false)
                            }
                            .font(.system(size: 9.5, weight: .semibold))
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(maxHeight: 96)
        .padding(6)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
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
                viewModel.openSettings(section: .backup)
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
