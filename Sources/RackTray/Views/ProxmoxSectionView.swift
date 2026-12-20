import AppKit
import RackTrayCore
import SwiftUI

public struct ProxmoxSectionView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        GlassCard(tint: viewModel.themePalette.cardTint) {
            VStack(alignment: .leading, spacing: 10) {
                header

                if let actionMessage = viewModel.proxmoxActionMessage {
                    HStack(spacing: 6) {
                        Image(systemName: viewModel.proxmoxActionIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(viewModel.proxmoxActionIsError ? .red : .green)
                        Text(actionMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(viewModel.proxmoxActionIsError ? .red : .primary)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Button {
                            viewModel.proxmoxActionMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background((viewModel.proxmoxActionIsError ? Color.red : Color.green).opacity(0.11), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                if let snapshot = viewModel.proxmoxSnapshot {
                    OfflineModuleOverlay(
                        isOffline: viewModel.isProxmoxOffline,
                        errorMessage: viewModel.proxmoxError,
                        lastUpdated: snapshot.fetchedAt,
                        onRetry: { Task { await viewModel.refreshProxmox() } }
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            metricsRow(snapshot)
                            lxcSection(snapshot)
                            zfsSection(snapshot)
                        }
                    }
                } else if let error = viewModel.proxmoxError {
                    OfflineModuleInlineBanner(
                        title: "Proxmox VE Offline",
                        errorMessage: error,
                        onRetry: { Task { await viewModel.refreshProxmox() } }
                    )
                } else {
                    unconfiguredView
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "server.rack")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(viewModel.themePalette.proxmoxAccent)

            if let snapshot = viewModel.proxmoxSnapshot, snapshot.availableNodes.count > 1 {
                Menu {
                    ForEach(snapshot.availableNodes) { node in
                        Button {
                            viewModel.selectProxmoxNode(node.node)
                        } label: {
                            HStack {
                                Text(node.node)
                                if node.node == snapshot.nodeName {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(snapshot.nodeName)
                            .font(.system(size: 12.5, weight: .semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Switch Proxmox cluster node")
            } else {
                Text(viewModel.proxmoxSnapshot?.nodeName ?? "Proxmox VE")
                    .font(.system(size: 12.5, weight: .semibold))
            }

            if viewModel.settings.demoModeEnabled {
                Text("DEMO")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.purple)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(.purple.opacity(0.16), in: Capsule())
            }

            Spacer()

            if viewModel.isRefreshingProxmox || viewModel.isRunningNodePowerAction {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.8)
            } else if viewModel.isProxmoxOffline {
                Text("OFFLINE")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.orange.opacity(0.15), in: Capsule())
            } else if let snapshot = viewModel.proxmoxSnapshot {
                Text("up \(formatUptime(snapshot.uptimeSeconds))")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if viewModel.settings.enableProxmoxNodeActions, !viewModel.isProxmoxOffline, let snapshot = viewModel.proxmoxSnapshot {
                Menu {
                    Button {
                        confirmAndRunNodeAction(.reboot, nodeName: snapshot.nodeName)
                    } label: {
                        Label("Restart \(snapshot.nodeName)…", systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) {
                        confirmAndRunNodeAction(.shutdown, nodeName: snapshot.nodeName)
                    } label: {
                        Label("Shutdown \(snapshot.nodeName)…", systemImage: "power")
                    }
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Node Power Actions")
            }

            if viewModel.settings.proxmoxWebGUIURL != nil {
                Button {
                    viewModel.openProxmoxWebGUI()
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Open Proxmox Web GUI")
            }
        }
    }

    private func confirmAndRunNodeAction(_ action: NodePowerAction, nodeName: String) {
        viewModel.onModalPickerStateChange?(true)
        defer { viewModel.onModalPickerStateChange?(false) }

        let alert = NSAlert()
        alert.alertStyle = action == .shutdown ? .critical : .warning
        alert.messageText = "\(action.displayName) \"\(nodeName)\"?"
        alert.informativeText = action == .shutdown
            ? "This will gracefully shut down Proxmox node \(nodeName) and stop all running VMs and LXC containers."
            : "This will reboot Proxmox node \(nodeName) and temporarily interrupt all running VMs and LXC containers."
        alert.addButton(withTitle: action.displayName)
        alert.addButton(withTitle: "Cancel")

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            Task { await viewModel.runNodeAction(action) }
        }
    }

    private func metricsRow(_ snapshot: ProxmoxSnapshot) -> some View {
        let palette = viewModel.themePalette
        return HStack(spacing: 8) {
            MetricRingView(
                title: "CPU",
                percent: snapshot.cpuPercent,
                subtitle: snapshot.cpuCores > 0 ? "\(snapshot.cpuCores) threads" : "Node load",
                baseTint: palette.cpuRing
            )

            MetricRingView(
                title: "RAM",
                percent: snapshot.memoryPercent,
                subtitle: "\(formatBytesCompact(snapshot.memoryUsedBytes)) / \(formatBytesCompact(snapshot.memoryTotalBytes))",
                baseTint: palette.ramRing
            )
        }
    }

    private func lxcSection(_ snapshot: ProxmoxSnapshot) -> some View {
        let watched = snapshot.watchedContainers(matching: viewModel.settings.watchedContainerNames)
        let runningTotal = snapshot.containers.filter(\.isRunning).count

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("LXC CONTAINERS")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)
                Spacer()
                if !snapshot.containers.isEmpty {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            viewModel.showAllContainers.toggle()
                        }
                    } label: {
                        Text(viewModel.showAllContainers
                             ? "Show Watched"
                             : "\(runningTotal)/\(snapshot.containers.count) running")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if viewModel.showAllContainers {
                VStack(spacing: 4) {
                    ForEach(snapshot.containers) { ct in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(ct.isRunning ? Color.green : Color.secondary.opacity(0.5))
                                .frame(width: 6, height: 6)
                            Text(ct.displayName)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Text("#\(ct.vmid)")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                            Spacer()
                            if ct.isRunning, let mem = ct.mem {
                                Text(formatBytesCompact(mem))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(ct.status)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }

                            if viewModel.settings.enableProxmoxLXCActions {
                                lxcActionMenu(for: ct)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 95), spacing: 6)],
                    alignment: .leading,
                    spacing: 6
                ) {
                    ForEach(watched) { item in
                        watchedContainerPill(item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func lxcActionMenu(for ct: LXCContainer) -> some View {
        if viewModel.busyContainerVMIDs.contains(ct.vmid) {
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.65)
                .frame(width: 16, height: 16)
        } else {
            Menu {
                if !ct.isRunning {
                    Button {
                        Task { await viewModel.runLXCAction(.start, container: ct) }
                    } label: {
                        Label("Start", systemImage: "play.fill")
                    }
                } else {
                    Button {
                        Task { await viewModel.runLXCAction(.reboot, container: ct) }
                    } label: {
                        Label("Restart", systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) {
                        Task { await viewModel.runLXCAction(.stop, container: ct) }
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Container Actions")
        }
    }

    @ViewBuilder
    private func watchedContainerPill(_ item: WatchedLXCMatch) -> some View {
        let isRunning = item.container?.isRunning == true
        let isMissing = item.container == nil
        let tint: Color = isMissing ? .secondary : (isRunning ? .green : .red)
        let isBusy = item.container.map { viewModel.busyContainerVMIDs.contains($0.vmid) } ?? false
        let actionsEnabled = viewModel.settings.enableProxmoxLXCActions && item.container != nil

        let pillContent = HStack(spacing: 5) {
            if isBusy {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.55)
                    .frame(width: 8, height: 8)
            } else {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
            }
            Text(item.container?.displayName ?? item.queryName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isMissing ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if isMissing {
                Text("—")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            } else if actionsEnabled {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary.opacity(0.75))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(tint.opacity(isMissing ? 0.06 : 0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 0.6)
        )

        if actionsEnabled, let ct = item.container {
            // Keep the styled status pill underneath and overlay a transparent Menu hit target
            // so AppKit's borderlessButton Menu style never strips the green/red pill styling.
            pillContent
                .overlay {
                    Menu {
                        if !ct.isRunning {
                            Button {
                                Task { await viewModel.runLXCAction(.start, container: ct) }
                            } label: {
                                Label("Start \(ct.displayName)", systemImage: "play.fill")
                            }
                        } else {
                            Button {
                                Task { await viewModel.runLXCAction(.reboot, container: ct) }
                            } label: {
                                Label("Restart \(ct.displayName)", systemImage: "arrow.clockwise")
                            }
                            Button(role: .destructive) {
                                Task { await viewModel.runLXCAction(.stop, container: ct) }
                            } label: {
                                Label("Stop \(ct.displayName)", systemImage: "stop.fill")
                            }
                        }
                    } label: {
                        Rectangle()
                            .fill(Color.white.opacity(0.001))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                }
                .help("Click for LXC actions")
        } else {
            pillContent
        }
    }

    @ViewBuilder
    private func zfsSection(_ snapshot: ProxmoxSnapshot) -> some View {
        if !snapshot.zfsPools.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("ZFS POOLS")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)

                ForEach(snapshot.zfsPools) { pool in
                    zfsPoolRow(pool)
                }
            }
        }
    }

    private func zfsPoolRow(_ pool: ZFSPoolStatus) -> some View {
        let healthColor: Color = switch pool.health {
        case .online: .green
        case .degraded: .orange
        case .faulted, .offline: .red
        case .unknown: .secondary
        }

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "externaldrive.connected.to.line.below")
                    .font(.system(size: 11))
                    .foregroundStyle(healthColor)
                Text(pool.name)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                Spacer()
                if pool.sizeBytes > 0 {
                    Text("\(formatBytesCompact(pool.allocBytes)) / \(formatBytesCompact(pool.sizeBytes))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                StatusPill(
                    label: pool.health.rawValue,
                    color: healthColor,
                    isPulsing: pool.isResilvering || pool.health == .degraded || pool.health == .faulted
                )
            }

            if pool.sizeBytes > 0 {
                ProgressView(value: pool.usedRatio)
                    .progressViewStyle(.linear)
                    .tint(pool.usedRatio > 0.85 ? .orange : viewModel.themePalette.ramRing)
                    .scaleEffect(y: 0.75)
            }

            if pool.isResilvering || pool.isScrubbing {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Image(systemName: pool.isResilvering ? "arrow.triangle.2.circlepath" : "magnifyingglass")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text(pool.isResilvering ? "Resilver in Progress" : "Scrub in Progress")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.orange)
                        Spacer()
                        if let pct = pool.resilverProgressPercent {
                            Text(String(format: "%.1f%%", pct))
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.orange)
                        }
                    }

                    if let pct = pool.resilverProgressPercent {
                        ProgressView(value: pct / 100.0)
                            .progressViewStyle(.linear)
                            .tint(.orange)
                            .scaleEffect(y: 0.7)
                    }

                    if let scan = pool.scanSummary {
                        Text(scan)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(7)
                .background(.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else if pool.totalIOErrors > 0 || pool.errorSummary != nil {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                    Text(pool.errorSummary ?? "I/O Errors — R:\(pool.readErrors) W:\(pool.writeErrors) C:\(pool.checksumErrors)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }
        }
        .padding(8)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var unconfiguredView: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Connect Proxmox VE")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("Add host URL & API token in Settings, or toggle Demo Mode.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Configure") {
                viewModel.openSettings(section: .proxmox)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    private func formatBytesCompact(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useTB, .useMB]
        formatter.countStyle = .binary
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }

    private func formatUptime(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int(seconds) / 60
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes % (60 * 24)) / 60
        let mins = totalMinutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }
}
