import Foundation

/// Resolves the macOS menu bar icon and percentage badge from current module telemetry,
/// resetting back to default (or the next online active module) whenever an active module goes offline.
public enum MenuBarStatusResolver {
    public struct ResolvedStatus: Sendable, Equatable {
        public let symbolName: String
        public let badgeText: String?

        public init(symbolName: String, badgeText: String?) {
            self.symbolName = symbolName
            self.badgeText = badgeText
        }
    }

    /// Single-instance compatibility overload.
    public static func resolve(
        defaultSymbolName: String,
        showBackupModule: Bool,
        offloadState: OffloadRunState,
        showRipperModule: Bool,
        ripperSnapshot: RipperSnapshot?,
        isRipperOffline: Bool,
        showHandBrakeModule: Bool,
        handBrakeEnabled: Bool,
        handBrakeSnapshot: RipperSnapshot?,
        isHandBrakeOffline: Bool,
        showProxmoxModule: Bool,
        proxmoxSnapshot: ProxmoxSnapshot?,
        isProxmoxOffline: Bool
    ) -> ResolvedStatus {
        resolveMultiInstance(
            defaultSymbolName: defaultSymbolName,
            showBackupModule: showBackupModule,
            backupStates: [offloadState],
            showRipperModule: showRipperModule,
            ripperStates: [(snapshot: ripperSnapshot, isOffline: isRipperOffline)],
            showEngramModule: false,
            engramStates: [],
            showHandBrakeModule: showHandBrakeModule && handBrakeEnabled,
            handBrakeStates: [(snapshot: handBrakeSnapshot, isOffline: isHandBrakeOffline)],
            showProxmoxModule: showProxmoxModule,
            proxmoxSnapshot: proxmoxSnapshot,
            isProxmoxOffline: isProxmoxOffline
        )
    }

    /// Multi-instance resolver across all Backup Profiles, ARM instances, Engram instances,
    /// HandBrake instances, and Proxmox VE ZFS alerts.
    public static func resolveMultiInstance(
        defaultSymbolName: String,
        showBackupModule: Bool,
        backupStates: [OffloadRunState],
        showRipperModule: Bool,
        ripperStates: [(snapshot: RipperSnapshot?, isOffline: Bool)],
        showEngramModule: Bool,
        engramStates: [(snapshot: EngramSnapshot?, isOffline: Bool)],
        showHandBrakeModule: Bool,
        handBrakeStates: [(snapshot: RipperSnapshot?, isOffline: Bool)],
        showProxmoxModule: Bool,
        proxmoxSnapshot: ProxmoxSnapshot?,
        isProxmoxOffline: Bool
    ) -> ResolvedStatus {
        if showBackupModule {
            for state in backupStates where state.isRunning {
                let badge: String?
                if case .running(let progress) = state, let pct = progress.totalPercent {
                    badge = "\(Int(pct.rounded()))%"
                } else {
                    badge = nil
                }
                return ResolvedStatus(symbolName: "arrow.triangle.2.circlepath.circle.fill", badgeText: badge)
            }
        }

        if showRipperModule {
            for item in ripperStates where !item.isOffline {
                if let rip = item.snapshot?.primaryJob, rip.stage.isActive {
                    let badge = rip.progressPercent.map { "\(Int($0.rounded()))%" }
                    return ResolvedStatus(symbolName: "opticaldisc.fill", badgeText: badge)
                }
            }
        }

        if showEngramModule {
            for item in engramStates where !item.isOffline {
                if let job = item.snapshot?.activeJobs.first {
                    let badge = job.progressPercent.map { "\(Int($0.rounded()))%" }
                    return ResolvedStatus(symbolName: "opticaldisc.fill", badgeText: badge)
                }
            }
        }

        if showHandBrakeModule {
            for item in handBrakeStates where !item.isOffline {
                if let hb = item.snapshot?.primaryJob, hb.stage.isActive {
                    let badge = hb.progressPercent.map { "\(Int($0.rounded()))%" }
                    return ResolvedStatus(symbolName: "film.fill", badgeText: badge)
                }
            }
        }

        if showEngramModule {
            for item in engramStates where !item.isOffline {
                if item.snapshot?.reviewJobs.isEmpty == false {
                    return ResolvedStatus(symbolName: "exclamationmark.circle.fill", badgeText: "Review")
                }
            }
        }

        if showProxmoxModule, !isProxmoxOffline, proxmoxSnapshot?.hasZFSAlert == true {
            return ResolvedStatus(symbolName: "exclamationmark.triangle.fill", badgeText: nil)
        }

        return ResolvedStatus(symbolName: defaultSymbolName, badgeText: nil)
    }
}
