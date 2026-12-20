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
        if showBackupModule, offloadState.isRunning {
            let badge: String?
            if case .running(let progress) = offloadState, let pct = progress.totalPercent {
                badge = "\(Int(pct.rounded()))%"
            } else {
                badge = nil
            }
            return ResolvedStatus(symbolName: "arrow.triangle.2.circlepath.circle.fill", badgeText: badge)
        }

        if showRipperModule, !isRipperOffline, let rip = ripperSnapshot?.primaryJob, rip.stage.isActive {
            let badge = rip.progressPercent.map { "\(Int($0.rounded()))%" }
            return ResolvedStatus(symbolName: "opticaldisc.fill", badgeText: badge)
        }

        if showHandBrakeModule, handBrakeEnabled, !isHandBrakeOffline,
           let hb = handBrakeSnapshot?.primaryJob, hb.stage.isActive {
            let badge = hb.progressPercent.map { "\(Int($0.rounded()))%" }
            return ResolvedStatus(symbolName: "film.fill", badgeText: badge)
        }

        if showProxmoxModule, !isProxmoxOffline, proxmoxSnapshot?.hasZFSAlert == true {
            return ResolvedStatus(symbolName: "exclamationmark.triangle.fill", badgeText: nil)
        }

        return ResolvedStatus(symbolName: defaultSymbolName, badgeText: nil)
    }
}
