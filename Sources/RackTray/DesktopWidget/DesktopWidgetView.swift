import AppKit
import RackTrayCore
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

/// Native Tahoe-style translucent desktop glass widget rendered inside a borderless desktop-level panel.
public struct DesktopWidgetView: View {
    @Bindable var viewModel: HUDViewModel
    @ViewState private var isHovering = false
    @ViewState private var dragStartMouse: NSPoint?

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    private var config: DesktopWidgetConfig {
        viewModel.settings.desktopWidget
    }

    private var palette: RackTrayPalette {
        viewModel.themePalette
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        widgetSurface(shape: shape)
            .overlay(alignment: .topTrailing) {
                if isHovering {
                    hoverControls
                        .padding(10)
                        .transition(.opacity)
                }
            }
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.16)) {
                    isHovering = hovering
                }
            }
            // Screen-coordinate drag gesture moves the borderless NSPanel reliably anywhere on desktop
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { _ in
                        guard !config.locked else { return }
                        let currentMouse = NSEvent.mouseLocation
                        if dragStartMouse == nil {
                            dragStartMouse = currentMouse
                            viewModel.onDesktopWidgetDragStart?()
                        }
                        guard let start = dragStartMouse else { return }
                        viewModel.onDesktopWidgetDragMove?(currentMouse.x - start.x, currentMouse.y - start.y)
                    }
                    .onEnded { _ in
                        if dragStartMouse != nil {
                            dragStartMouse = nil
                            viewModel.onDesktopWidgetDragEnd?()
                        }
                    }
            )
            .contextMenu {
                widgetContextMenu
            }
    }

    @ViewBuilder
    private func widgetSurface(shape: RoundedRectangle) -> some View {
        let content = widgetBody
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .background(palette.cardTint ?? Color.clear, in: shape)
                .glassEffect(.regular, in: shape)
                .overlay(
                    shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.85)
                )
        } else {
            materialSurface(content: content, shape: shape)
        }
        #else
        materialSurface(content: content, shape: shape)
        #endif
    }

    private func materialSurface<V: View>(content: V, shape: RoundedRectangle) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .background(palette.cardTint ?? Color.clear, in: shape)
            .overlay(
                shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.85)
            )
    }

    // MARK: - Size Layouts

    @ViewBuilder
    private var widgetBody: some View {
        switch config.size {
        case .small:
            smallLayout
        case .medium:
            mediumLayout
        case .large:
            largeLayout
        }
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            widgetHeader(compact: true)

            if let snapshot = viewModel.proxmoxSnapshot {
                OfflineModuleOverlay(
                    isOffline: viewModel.isProxmoxOffline,
                    errorMessage: nil,
                    lastUpdated: snapshot.fetchedAt,
                    compact: true,
                    onRetry: nil
                ) {
                    HStack(spacing: 12) {
                        compactRing(label: "CPU", percent: snapshot.cpuPercent, tint: palette.cpuRing)
                        compactRing(label: "RAM", percent: snapshot.memoryPercent, tint: palette.ramRing)
                    }
                    .frame(maxWidth: .infinity)
                }

                Spacer(minLength: 0)

                if let activeJob = activeMediaJob {
                    activeMediaMiniPill(activeJob)
                } else {
                    smallFooterStatus(snapshot)
                }
            } else if viewModel.isProxmoxOffline {
                Spacer(minLength: 0)
                offlineWidgetNotice(compact: true)
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                unconfiguredNotice(compact: true)
                Spacer(minLength: 0)
            }
        }
    }

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            widgetHeader(compact: false)

            if let snapshot = viewModel.proxmoxSnapshot {
                OfflineModuleOverlay(
                    isOffline: viewModel.isProxmoxOffline,
                    errorMessage: nil,
                    lastUpdated: snapshot.fetchedAt,
                    compact: true,
                    onRetry: nil
                ) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 6) {
                            HStack(spacing: 10) {
                                compactRing(label: "CPU", percent: snapshot.cpuPercent, tint: palette.cpuRing)
                                compactRing(label: "RAM", percent: snapshot.memoryPercent, tint: palette.ramRing)
                            }
                            Text("\(formatBytesCompact(snapshot.memoryUsedBytes)) / \(formatBytesCompact(snapshot.memoryTotalBytes))")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(width: 138)

                        Divider().opacity(0.3)

                        VStack(alignment: .leading, spacing: 6) {
                            watchedLXCWrap(snapshot, maxCount: 4)

                            if let pool = snapshot.zfsPools.first(where: { $0.health != .online || $0.isResilvering }) ?? snapshot.zfsPools.first {
                                zfsCompactRow(pool)
                            }

                            if let activeJob = activeMediaJob {
                                activeMediaMiniPill(activeJob)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else if viewModel.isProxmoxOffline {
                Spacer(minLength: 0)
                offlineWidgetNotice(compact: false)
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                unconfiguredNotice(compact: false)
                Spacer(minLength: 0)
            }
        }
    }

    private var largeLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            widgetHeader(compact: false)

            if let snapshot = viewModel.proxmoxSnapshot {
                OfflineModuleOverlay(
                    isOffline: viewModel.isProxmoxOffline,
                    errorMessage: nil,
                    lastUpdated: snapshot.fetchedAt,
                    compact: true,
                    onRetry: nil
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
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

                        watchedLXCWrap(snapshot, maxCount: 6)

                        if !snapshot.zfsPools.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(snapshot.zfsPools.prefix(2)) { pool in
                                    zfsCompactRow(pool)
                                }
                            }
                        }
                    }
                }
            } else if viewModel.isProxmoxOffline {
                offlineWidgetNotice(compact: false)
            } else {
                unconfiguredNotice(compact: false)
            }

            Divider().opacity(0.3)

            VStack(alignment: .leading, spacing: 6) {
                if viewModel.settings.showRipperModule {
                    mediaSummaryRow(
                        title: viewModel.settings.enabledARMInstances.count > 1 ? "ARM Rippers" : (viewModel.settings.hasAnyEnabledHandBrake ? "ARM Ripper" : "Disc Ripper"),
                        icon: "opticaldisc",
                        tint: palette.armAccent,
                        job: activeARMJob,
                        isOffline: viewModel.isRipperOffline,
                        idleText: "Drive idle"
                    )
                }

                if viewModel.settings.showEngramModule {
                    engramSummaryRow(tint: palette.engramAccent)
                }

                if viewModel.settings.hasAnyEnabledHandBrake && viewModel.settings.showHandBrakeModule {
                    mediaSummaryRow(
                        title: "HandBrake",
                        icon: "film.stack",
                        tint: palette.handBrakeAccent,
                        job: activeHandBrakeJob,
                        isOffline: viewModel.isHandBrakeOffline,
                        idleText: "Encoder idle"
                    )
                }
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Subcomponents

    private func widgetHeader(compact: Bool) -> some View {
        HStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [palette.primary.opacity(0.94), palette.secondary.opacity(0.90)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 20, height: 20)
                Image(systemName: viewModel.settings.menuBarIcon.symbolName)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }

            Text(viewModel.proxmoxSnapshot?.nodeName ?? "RackTray")
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .lineLimit(1)

            if !compact, let up = viewModel.proxmoxSnapshot?.uptimeSeconds, up > 0 {
                Text("· up \(formatUptime(up))")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if config.locked && !isHovering {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary.opacity(0.6))
            }
        }
    }

    private func compactRing(label: String, percent: Double, tint: Color) -> some View {
        let activeColor: Color = percent >= 90 ? .red : (percent >= 75 ? .orange : tint)
        return VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(.primary.opacity(0.12), lineWidth: 5.5)
                Circle()
                    .trim(from: 0, to: min(max(percent / 100.0, 0), 1))
                    .stroke(activeColor.gradient, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(duration: 0.45), value: percent)
                Text("\(Int(percent.rounded()))%")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 52, height: 52)

            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func smallFooterStatus(_ snapshot: ProxmoxSnapshot) -> some View {
        let running = snapshot.containers.filter(\.isRunning).count
        let zfsHealthy = !snapshot.hasZFSAlert
        return HStack(spacing: 6) {
            Circle()
                .fill(zfsHealthy ? Color.green : Color.orange)
                .frame(width: 6, height: 6)
            Text(zfsHealthy ? "ZFS OK" : "ZFS Alert")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(zfsHealthy ? Color.secondary : Color.orange)
            Spacer()
            Text("\(running)/\(snapshot.containers.count) CT")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.primary.opacity(0.05), in: Capsule())
    }

    private func watchedLXCWrap(_ snapshot: ProxmoxSnapshot, maxCount: Int) -> some View {
        let watched = Array(snapshot.watchedContainers(matching: viewModel.settings.watchedContainerNames).prefix(maxCount))
        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 74), spacing: 5)],
            alignment: .leading,
            spacing: 5
        ) {
            ForEach(watched) { item in
                let isRunning = item.container?.isRunning == true
                let isMissing = item.container == nil
                let tint: Color = isMissing ? .secondary : (isRunning ? .green : .red)

                HStack(spacing: 4) {
                    Circle()
                        .fill(tint)
                        .frame(width: 5.5, height: 5.5)
                    Text(item.container?.displayName ?? item.queryName)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
    }

    private func zfsCompactRow(_ pool: ZFSPoolStatus) -> some View {
        let healthColor: Color = switch pool.health {
        case .online: .green
        case .degraded: .orange
        case .faulted, .offline: .red
        case .unknown: .secondary
        }

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle()
                    .fill(healthColor)
                    .frame(width: 6, height: 6)
                Text(pool.name)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                if pool.isResilvering, let pct = pool.resilverProgressPercent {
                    Text("Resilver \(Int(pct.rounded()))%")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.orange)
                } else {
                    Text("\(Int((pool.usedRatio * 100).rounded()))%")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            ProgressView(value: pool.isResilvering ? ((pool.resilverProgressPercent ?? 0) / 100.0) : pool.usedRatio)
                .progressViewStyle(.linear)
                .tint(pool.isResilvering ? .orange : (pool.usedRatio > 0.85 ? .orange : palette.ramRing))
                .scaleEffect(y: 0.65)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var activeARMJob: RipJob? {
        for inst in viewModel.settings.enabledARMInstances {
            if !viewModel.isProfileOffline(inst.id, in: viewModel.armErrors),
               let job = viewModel.armSnapshots[inst.id]?.primaryJob,
               job.stage.isActive {
                return job
            }
        }
        return nil
    }

    private var activeEngramJob: EngramJob? {
        for inst in viewModel.settings.enabledEngramInstances {
            if !viewModel.isProfileOffline(inst.id, in: viewModel.engramErrors),
               let job = viewModel.engramSnapshots[inst.id]?.activeJobs.first {
                return job
            }
        }
        for inst in viewModel.settings.enabledEngramInstances {
            if !viewModel.isProfileOffline(inst.id, in: viewModel.engramErrors),
               let job = viewModel.engramSnapshots[inst.id]?.reviewJobs.first {
                return job
            }
        }
        return nil
    }

    private var activeHandBrakeJob: RipJob? {
        for inst in viewModel.settings.enabledHandBrakeInstances {
            if !viewModel.isProfileOffline(inst.id, in: viewModel.handBrakeErrors),
               let job = viewModel.handBrakeSnapshots[inst.id]?.primaryJob,
               job.stage.isActive {
                return job
            }
        }
        return nil
    }

    private var activeMediaJob: RipJob? {
        if viewModel.settings.showRipperModule, let rip = activeARMJob {
            return rip
        }
        if viewModel.settings.showEngramModule, let eng = activeEngramJob, eng.stage.isActive {
            let titleWithEp = eng.currentEpisode.map { "\(eng.title) · \($0)" } ?? eng.title
            return RipJob(id: eng.id, title: titleWithEp, stage: .ripping, progressPercent: eng.progressPercent)
        }
        if viewModel.settings.hasAnyEnabledHandBrake, viewModel.settings.showHandBrakeModule, let hb = activeHandBrakeJob {
            return hb
        }
        return nil
    }

    private func engramSummaryRow(tint: Color) -> some View {
        let job = activeEngramJob
        let isOffline = viewModel.isEngramOffline

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: isOffline ? "wifi.slash" : "sparkles.tv")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isOffline ? .orange : (job?.stage == .reviewNeeded ? .orange : tint))
                Text("Engram")
                    .font(.system(size: 10.5, weight: .semibold))
                Spacer()
                if isOffline {
                    Text("Offline")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                } else if let job, job.stage == .reviewNeeded {
                    Text("Review · \(job.title)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else if let job, job.stage.isActive {
                    let epSuffix = job.currentEpisode.map { " \($0)" } ?? ""
                    Text("\(job.title)\(epSuffix)")
                        .font(.system(size: 10))
                        .lineLimit(1)
                    if let pct = job.progressPercent {
                        Text("\(Int(pct.rounded()))%")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(tint)
                    }
                } else {
                    Text("Drive idle")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            if !isOffline, let job, job.stage.isActive, let pct = job.progressPercent {
                ProgressView(value: pct / 100.0)
                    .progressViewStyle(.linear)
                    .tint(tint)
                    .scaleEffect(y: 0.7)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func activeMediaMiniPill(_ job: RipJob) -> some View {
        let tint = job.stage == .transcoding ? palette.handBrakeAccent : palette.armAccent
        return HStack(spacing: 5) {
            Image(systemName: job.stage == .transcoding ? "film.fill" : "opticaldisc.fill")
                .font(.system(size: 9.5))
                .foregroundStyle(tint)
            Text(job.title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let pct = job.progressPercent {
                Text("\(Int(pct.rounded()))%")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(tint.opacity(0.14), in: Capsule())
    }

    private func mediaSummaryRow(title: String, icon: String, tint: Color, job: RipJob?, isOffline: Bool, idleText: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: isOffline ? "wifi.slash" : icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isOffline ? .orange : tint)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                Spacer()
                if isOffline {
                    Text("Offline")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                } else if let job, job.stage.isActive {
                    Text(job.title)
                        .font(.system(size: 10))
                        .lineLimit(1)
                    if let pct = job.progressPercent {
                        Text("\(Int(pct.rounded()))%")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(tint)
                    }
                } else {
                    Text(idleText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            if !isOffline, let job, job.stage.isActive, let pct = job.progressPercent {
                ProgressView(value: pct / 100.0)
                    .progressViewStyle(.linear)
                    .tint(tint)
                    .scaleEffect(y: 0.7)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func offlineWidgetNotice(compact: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Proxmox Offline")
                    .font(.system(size: 11, weight: .semibold))
                if !compact {
                    Text("Unable to reach host.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func unconfiguredNotice(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(compact ? "Connect Proxmox" : "Connect Proxmox VE or Enable Demo Mode")
                .font(.system(size: 11, weight: .semibold))
            Text("Click the RackTray menu bar icon to configure.")
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Hover Controls & Right-Click Menu

    private var hoverControls: some View {
        HStack(spacing: 4) {
            Button {
                var next = config
                next.locked.toggle()
                viewModel.updateDesktopWidget(next)
            } label: {
                Image(systemName: config.locked ? "lock.fill" : "lock.open")
                    .font(.system(size: 9.5, weight: .semibold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .background(.ultraThinMaterial, in: Circle())
            .help(config.locked ? "Unlock widget position" : "Lock widget position")

            Button {
                var next = config
                next.enabled = false
                viewModel.updateDesktopWidget(next)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .background(.ultraThinMaterial, in: Circle())
            .help("Hide Desktop Widget")
        }
    }

    @ViewBuilder
    private var widgetContextMenu: some View {
        Menu("Widget Size") {
            ForEach(DesktopWidgetSize.allCases) { size in
                Button {
                    var next = config
                    next.size = size
                    viewModel.updateDesktopWidget(next)
                } label: {
                    if config.size == size {
                        Label(size.displayName, systemImage: "checkmark")
                    } else {
                        Text(size.displayName)
                    }
                }
            }
        }

        Button {
            var next = config
            next.floatOnTop.toggle()
            viewModel.updateDesktopWidget(next)
        } label: {
            Text(config.floatOnTop ? "Pin to Desktop Wallpaper" : "Float Above Windows")
        }

        Button {
            var next = config
            next.locked.toggle()
            viewModel.updateDesktopWidget(next)
        } label: {
            Text(config.locked ? "Unlock Position" : "Lock Position")
        }

        Divider()

        Button("Refresh Now") {
            Task { await viewModel.refreshAll() }
        }

        Button("Hide Desktop Widget") {
            var next = config
            next.enabled = false
            viewModel.updateDesktopWidget(next)
        }
    }

    // MARK: - Formatting Helpers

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
        if days > 0 { return "\(days)d \(hours)h" }
        let mins = totalMinutes % 60
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }
}
