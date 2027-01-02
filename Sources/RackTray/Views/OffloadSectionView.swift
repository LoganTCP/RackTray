import AppKit
import RackTrayCore
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

public struct OffloadSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let accent = viewModel.themePalette.backupAccent
        let profiles = viewModel.settings.enabledBackupProfiles
        let anyCleanupRunning = profiles.contains { p in
            viewModel.backupState(for: p.id).isRunning && viewModel.activeBackupMode(for: p.id) == .serverCleanup
        }

        return GlassCard(tint: viewModel.themePalette.cardTint) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.forward.app.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("Folder Backup")
                        .font(.system(size: 12.5, weight: .semibold))
                    if profiles.count > 1 {
                        Text("(\(profiles.count))")
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    if profiles.count == 1, let only = profiles.first, only.config.schedule.isEnabled {
                        scheduleBadge(only.config.schedule.summaryText)
                    }

                    Text(anyCleanupRunning ? "Server Cleanup · --delete" : "One-Way · No --delete")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(anyCleanupRunning ? .orange : accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((anyCleanupRunning ? Color.orange : accent).opacity(0.14), in: Capsule())

                    if profiles.count == 1, let only = profiles.first, only.config.isConfigured {
                        finderShortcutButtons(for: only)
                    }
                }

                if profiles.isEmpty {
                    unconfiguredRow
                } else if profiles.count == 1, let only = profiles.first {
                    if only.config.isConfigured {
                        BackupProfileRowView(
                            viewModel: viewModel,
                            profile: only,
                            isMultiProfile: false
                        )
                    } else {
                        unconfiguredRow
                    }
                } else {
                    VStack(spacing: 6) {
                        ForEach(profiles) { profile in
                            BackupProfileRowView(
                                viewModel: viewModel,
                                profile: profile,
                                isMultiProfile: true
                            )
                        }
                    }
                }
            }
        }
    }

    private func scheduleBadge(_ text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "clock.arrow.2.circlepath")
                .font(.system(size: 8.5, weight: .semibold))
            Text(text)
                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(.primary.opacity(0.07), in: Capsule())
        .help("Automatic scheduled backup")
    }

    @ViewBuilder
    private func finderShortcutButtons(for profile: BackupProfileConfig) -> some View {
        Button {
            viewModel.openBackupSourceInFinder(profileID: profile.id)
        } label: {
            Image(systemName: "folder")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Open Local Source Folder in Finder")

        if canOpenDestinationInFinder(for: profile) {
            Button {
                viewModel.openBackupDestinationInFinder(profileID: profile.id)
            } label: {
                Image(systemName: profile.config.targetType == .smb ? "externaldrive.fill" : "externaldrive.badge.wifi")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(
                profile.config.targetType == .smb
                    ? "Open SMB Destination Share in Finder"
                    : "Mount & Open Companion SMB Share in Finder"
            )
        }
    }

    private func canOpenDestinationInFinder(for profile: BackupProfileConfig) -> Bool {
        switch profile.config.targetType {
        case .smb:
            return !profile.config.destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .ssh:
            return profile.config.resolvedSSHSMBURL != nil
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
                viewModel.openSettings(section: .backup)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}

private struct BackupProfileRowView: View {
    @Bindable var viewModel: HUDViewModel
    let profile: BackupProfileConfig
    let isMultiProfile: Bool

    @ViewState private var showTroubleDetails = false
    @ViewState private var showErrorLog = false

    private var state: OffloadRunState {
        viewModel.backupState(for: profile.id)
    }

    private var activeMode: OffloadTransferMode {
        viewModel.activeBackupMode(for: profile.id)
    }

    private var canOpenDestinationInFinder: Bool {
        switch profile.config.targetType {
        case .smb:
            return !profile.config.destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .ssh:
            return profile.config.resolvedSSHSMBURL != nil
        }
    }

    private var isLogExpanded: Bool {
        viewModel.expandedRsyncLogProfileIDs.contains(profile.id)
    }

    var body: some View {
        let rowBody = VStack(alignment: .leading, spacing: 7) {
            if !profile.config.isConfigured {
                HStack(spacing: 6) {
                    Text(profile.displayName)
                        .font(.system(size: 11, weight: .semibold))
                    Text("· Incomplete setup")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Setup") {
                        viewModel.openSettings(section: .backup)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            } else {
                if isMultiProfile {
                    HStack(spacing: 6) {
                        Text(profile.displayName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                        if profile.config.schedule.isEnabled {
                            HStack(spacing: 3) {
                                Image(systemName: "clock.arrow.2.circlepath")
                                    .font(.system(size: 8, weight: .semibold))
                                Text(profile.config.schedule.summaryText)
                                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(.primary.opacity(0.07), in: Capsule())
                        }
                        Spacer(minLength: 4)
                    }
                }

                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        Button {
                            viewModel.openBackupSourceInFinder(profileID: profile.id)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "folder")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(shortPath(profile.config.sourcePath))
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
                                viewModel.openBackupDestinationInFinder(profileID: profile.id)
                            } label: {
                                destinationPathLabel
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(
                                profile.config.targetType == .smb
                                    ? "Click to open SMB share in Finder"
                                    : "Click to mount & open companion SMB share in Finder"
                            )
                        } else {
                            destinationPathLabel
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                    if state.isRunning {
                        Button(role: .destructive) {
                            viewModel.cancelOffload(profileID: profile.id)
                        } label: {
                            Label("Stop", systemImage: "stop.fill")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .layoutPriority(1)
                    } else {
                        HStack(spacing: 4) {
                            Button {
                                viewModel.startOffload(profileID: profile.id)
                            } label: {
                                Label("Back Up", systemImage: "paperplane.fill")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(viewModel.themePalette.backupAccent)
                            .controlSize(.small)

                            // Overlay transparent Menu over a styled pill button (Tahoe quirk)
                            ZStack {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, height: 22)
                                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(.primary.opacity(0.12), lineWidth: 0.6)
                                    )

                                Menu {
                                    Button(role: .destructive) {
                                        confirmAndStartServerCleanup()
                                    } label: {
                                        Label("Clean Up Server Copy…", systemImage: "trash")
                                    }

                                    Divider()

                                    Button {
                                        viewModel.openSettings(section: .backup)
                                    } label: {
                                        Label("Backup Settings…", systemImage: "slider.horizontal.3")
                                    }
                                } label: {
                                    Color.clear
                                        .frame(width: 24, height: 22)
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .frame(width: 24, height: 22)
                            }
                            .help("More backup actions (One-Time Server Cleanup)")
                        }
                        .layoutPriority(1)
                    }
                }

                if let quickError = viewModel.backupQuickActionErrors[profile.id] {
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

        if isMultiProfile {
            rowBody
                .padding(8)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            rowBody
        }
    }

    private var destinationPathLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
            Text(profile.config.targetType.displayName.uppercased())
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
            Text(shortPath(profile.config.destinationTarget))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder
    private var stateView: some View {
        switch state {
        case .idle:
            EmptyView()

        case .running(let progress):
            let isCleanup = activeMode == .serverCleanup
            let runTint: Color = isCleanup ? .orange : .teal
            VStack(alignment: .leading, spacing: 5) {
                if isCleanup {
                    HStack(spacing: 4) {
                        Image(systemName: "trash.circle.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text("One-time server cleanup (--delete --delete-excluded)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                        Spacer()
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.75)
                        Text(isCleanup ? "Total Cleanup" : "Total Progress")
                            .font(.system(size: 10.5, weight: .semibold))
                        if let totalItems = progress.totalItemsCount {
                            Text("\(progress.checkedItemsCount)/\(totalItems)")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let totalPct = progress.totalPercent {
                            Text("\(Int(totalPct.rounded()))%")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(runTint)
                        } else {
                            Text("Scanning…")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let totalPct = progress.totalPercent {
                        ProgressView(value: totalPct / 100.0)
                            .progressViewStyle(.linear)
                            .tint(runTint)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(runTint)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(progress.currentFile ?? (isCleanup ? "Scanning server copy…" : "Preparing file list…"))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if let pct = progress.filePercent {
                            Text("\(Int(pct.rounded()))%")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        if let rate = progress.transferRate {
                            Text(rate)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(runTint)
                        }
                    }

                    ProgressView(value: (progress.filePercent ?? 0.0) / 100.0)
                        .progressViewStyle(.linear)
                        .tint(runTint.opacity(progress.filePercent != nil ? 0.72 : 0.35))
                        .controlSize(.small)
                }

                HStack {
                    if isCleanup && progress.deletedItemsCount > 0 {
                        Text("\(progress.deletedItemsCount) removed · \(progress.filesTransferredCount) transferred")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(progress.filesTransferredCount) transferred")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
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
                        Button(isLogExpanded ? "Hide Log" : "Log") {
                            withAnimation(.snappy(duration: 0.2)) {
                                if isLogExpanded {
                                    viewModel.expandedRsyncLogProfileIDs.remove(profile.id)
                                } else {
                                    viewModel.expandedRsyncLogProfileIDs.insert(profile.id)
                                }
                            }
                        }
                        .font(.system(size: 10, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(runTint)
                    }
                }

                if isLogExpanded && !progress.recentLines.isEmpty {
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
            .background(runTint.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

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
                let unexcluded = skippedItems.filter { !viewModel.isBackupPatternExcluded($0.pattern, profileID: profile.id) }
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
                                viewModel.addBackupExcludePatterns(unexcluded.map(\.pattern), profileID: profile.id, retryAfter: false)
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
            let unexcluded = troubleItems.filter { !viewModel.isBackupPatternExcluded($0.pattern, profileID: profile.id) }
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
                                viewModel.addBackupExcludePatterns(unexcluded.map(\.pattern), profileID: profile.id, retryAfter: true)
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
                                viewModel.addBackupExcludePatterns(unexcluded.map(\.pattern), profileID: profile.id, retryAfter: false)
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
                    let alreadyExcluded = viewModel.isBackupPatternExcluded(item.pattern, profileID: profile.id)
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
                                viewModel.addBackupExcludePatterns([item.pattern], profileID: profile.id, retryAfter: false)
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

    private func confirmAndStartServerCleanup() {
        viewModel.onModalPickerStateChange?(true)
        defer { viewModel.onModalPickerStateChange?(false) }

        let destination = profile.config.destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        let excludeCount = profile.config.excludePatterns.count
        let excludeNote = excludeCount > 0
            ? "and any stale server copies matching your \(excludeCount) excluded pattern(s) "
            : ""

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Clean up server copy for \"\(profile.displayName)\"?"
        alert.informativeText = """
        This runs a one-time rsync pass with --delete --delete-excluded against:
        \(destination)

        Files removed from your Mac \(excludeNote)will be permanently deleted from the destination server. Your local Mac files are never touched, and normal / scheduled backups remain strictly one-way (no --delete).
        """
        let cleanButton = alert.addButton(withTitle: "Clean Up Server")
        cleanButton.hasDestructiveAction = true
        cleanButton.keyEquivalent = ""

        let cancelButton = alert.addButton(withTitle: "Cancel")
        cancelButton.keyEquivalent = "\r"

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            viewModel.startServerCleanupSync(profileID: profile.id)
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
