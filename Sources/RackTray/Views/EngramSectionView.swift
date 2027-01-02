import RackTrayCore
import SwiftUI

/// Multi-instance Engram (`Jsakkos/engram`) status card showing ARM-style stage/progress/ETA,
/// Human-in-the-Loop Review Needed alerts, and TV episode progress (current episode + remaining count).
public struct EngramSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.themePalette
        let instances = viewModel.settings.enabledEngramInstances

        return GlassCard(tint: palette.cardTint) {
            if instances.isEmpty {
                unconfiguredHeaderAndBody(tint: palette.engramAccent)
            } else if instances.count == 1, let inst = instances.first {
                singleEngramContent(instance: inst, tint: palette.engramAccent)
            } else {
                multiEngramContent(instances: instances, tint: palette.engramAccent)
            }
        }
    }

    private func unconfiguredHeaderAndBody(tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text("Engram")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Configure Engram")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Monitor Engram via HTTP API (:8000), SSH/Docker, or log file.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Setup") {
                    viewModel.openSettings(section: .media)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func singleEngramContent(instance: EngramInstanceConfig, tint: Color) -> some View {
        let snapshot = viewModel.engramSnapshots[instance.id]
        let error = viewModel.engramErrors[instance.id]
        let isOffline = viewModel.isProfileOffline(instance.id, in: viewModel.engramErrors)
        let isRefreshing = viewModel.refreshingEngramIDs.contains(instance.id)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(instance.displayName)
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

                if instance.resolvedWebGUIURL != nil {
                    Button {
                        viewModel.openEngramWebGUI(instance: instance)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Open \(instance.displayName) Web GUI")
                }
            }

            if let snapshot {
                OfflineModuleOverlay(
                    isOffline: isOffline,
                    errorMessage: error,
                    lastUpdated: snapshot.checkedAt,
                    onRetry: { Task { await viewModel.refreshEngramInstance(instance) } }
                ) {
                    if let job = snapshot.primaryJob {
                        EngramJobCardView(
                            job: job,
                            instanceLabel: nil,
                            accent: tint,
                            onOpenWebGUI: instance.resolvedWebGUIURL != nil ? { viewModel.openEngramWebGUI(instance: instance) } : nil
                        )
                    } else {
                        idleRow
                    }
                }
            } else if let error {
                OfflineModuleInlineBanner(
                    title: "\(instance.displayName) Offline",
                    errorMessage: error,
                    onRetry: { Task { await viewModel.refreshEngramInstance(instance) } }
                )
            } else if !instance.isConfigured && !viewModel.settings.demoModeEnabled {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Finish Engram Setup")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Add your Engram HTTP endpoint, SSH host, or log path.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Setup") {
                        viewModel.openSettings(section: .media)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else {
                idleRow
            }
        }
    }

    private func multiEngramContent(instances: [EngramInstanceConfig], tint: Color) -> some View {
        let activeCount = instances.filter { inst in
            !viewModel.isProfileOffline(inst.id, in: viewModel.engramErrors) &&
            viewModel.engramSnapshots[inst.id]?.activeJobs.isEmpty == false
        }.count
        let reviewCount = instances.filter { inst in
            !viewModel.isProfileOffline(inst.id, in: viewModel.engramErrors) &&
            viewModel.engramSnapshots[inst.id]?.reviewJobs.isEmpty == false
        }.count

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text("Engram")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("(\(instances.count))")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                if viewModel.isRefreshingEngram {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.8)
                } else {
                    if reviewCount > 0 {
                        Text("\(reviewCount) review")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.orange.opacity(0.15), in: Capsule())
                    }
                    if activeCount > 0 {
                        Text("\(activeCount) active")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(tint)
                    } else if reviewCount == 0 && viewModel.isEngramOffline {
                        Text("OFFLINE")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.orange.opacity(0.15), in: Capsule())
                    }
                }
            }

            VStack(spacing: 6) {
                ForEach(instances) { inst in
                    engramSubRow(instance: inst, tint: tint)
                }
            }
        }
    }

    @ViewBuilder
    private func engramSubRow(instance: EngramInstanceConfig, tint: Color) -> some View {
        let snapshot = viewModel.engramSnapshots[instance.id]
        let error = viewModel.engramErrors[instance.id]
        let isOffline = viewModel.isProfileOffline(instance.id, in: viewModel.engramErrors)

        if let snapshot {
            OfflineModuleOverlay(
                isOffline: isOffline,
                errorMessage: error,
                lastUpdated: snapshot.checkedAt,
                onRetry: { Task { await viewModel.refreshEngramInstance(instance) } }
            ) {
                if let job = snapshot.primaryJob {
                    EngramJobCardView(
                        job: job,
                        instanceLabel: instance.displayName,
                        accent: tint,
                        onOpenWebGUI: instance.resolvedWebGUIURL != nil ? { viewModel.openEngramWebGUI(instance: instance) } : nil
                    )
                } else {
                    compactIdleSubRow(instance: instance)
                }
            }
        } else if let error {
            OfflineModuleInlineBanner(
                title: "\(instance.displayName) Offline",
                errorMessage: error,
                onRetry: { Task { await viewModel.refreshEngramInstance(instance) } }
            )
        } else if !instance.isConfigured && !viewModel.settings.demoModeEnabled {
            HStack(spacing: 6) {
                Text(instance.displayName)
                    .font(.system(size: 11, weight: .semibold))
                Text("· Not configured")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Setup") {
                    viewModel.openSettings(section: .media)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(8)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            compactIdleSubRow(instance: instance)
        }
    }

    private func compactIdleSubRow(instance: EngramInstanceConfig) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(instance.displayName)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Text("· Drive idle")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if instance.resolvedWebGUIURL != nil {
                Button {
                    viewModel.openEngramWebGUI(instance: instance)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Open \(instance.displayName) Web GUI")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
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
}

private struct EngramJobCardView: View {
    let job: EngramJob
    let instanceLabel: String?
    let accent: Color
    let onOpenWebGUI: (() -> Void)?

    var body: some View {
        let stageColor: Color = switch job.stage {
        case .ripping: accent
        case .matching: .indigo
        case .organizing: .teal
        case .backingUp, .identifying: .blue
        case .reviewNeeded: .orange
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

                    if let badge = job.contentType.displayBadge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)

                if job.stage == .reviewNeeded, let onOpenWebGUI {
                    Button(action: onOpenWebGUI) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6, height: 6)
                            Text("Review")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Open Engram Web GUI to review")
                } else {
                    StatusPill(
                        label: job.stage.displayLabel,
                        color: stageColor,
                        isPulsing: job.stage.isActive
                    )
                    if let onOpenWebGUI, instanceLabel != nil {
                        Button(action: onOpenWebGUI) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Open Engram Web GUI")
                    }
                }
            }

            // TV Episode & Remaining Episodes strip
            if job.currentEpisode != nil || (job.remainingEpisodesCount != nil && (job.totalTitles ?? 0) > 1) || (job.currentTitle != nil && (job.totalTitles ?? 0) > 1) {
                HStack(spacing: 6) {
                    if let ep = job.currentEpisode {
                        Text("Ep \(ep)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(stageColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(stageColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    } else if let cur = job.currentTitle, cur > 0, let tot = job.totalTitles, tot > 0 {
                        Text("Title \(cur)/\(tot)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(stageColor)
                    }

                    Spacer(minLength: 4)

                    if let cur = job.currentTitle, cur > 0, let tot = job.totalTitles, tot > 1, job.currentEpisode != nil {
                        Text("Title \(cur)/\(tot)")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    if let remaining = job.remainingEpisodesCount {
                        Text(remaining == 0 ? "Final episode" : "\(remaining) left")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                    }
                }
            }

            if job.stage == .reviewNeeded, let reason = job.reviewReason, !reason.isEmpty {
                Text(reason)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            } else if let pct = job.progressPercent {
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView(value: pct / 100.0)
                        .progressViewStyle(.linear)
                        .tint(stageColor)

                    HStack(spacing: 8) {
                        Text(String(format: "%.1f%%", pct))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.primary)

                        if let speed = job.speed {
                            Text(speed)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let eta = job.formattedETA {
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

            if job.stage == .failed, let err = job.errorMessage, !err.isEmpty {
                Text(err)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else if let detail = job.detailLine, !detail.isEmpty, job.stage != .reviewNeeded {
                Text(detail)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(8)
        .background(
            (job.stage == .reviewNeeded ? Color.orange.opacity(0.08) : Color.primary.opacity(0.035)),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
    }
}
