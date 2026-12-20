import Foundation
import Testing
@testable import RackTrayCore

@Suite("Menu Bar Offline Reset & SMB Shortcuts")
struct MenuBarStatusAndShortcutTests {
    @Test("Menu bar icon and badge reset to default when active module goes offline")
    func menuBarResetsWhenActiveModuleGoesOffline() {
        let activeRip = RipperSnapshot(
            jobs: [RipJob(id: "arm-1", title: "Track 1", stage: .ripping, progressPercent: 42)],
            sourceDescription: "arm.local"
        )
        let activeHB = RipperSnapshot(
            jobs: [RipJob(id: "hb-1", title: "Movie", stage: .transcoding, progressPercent: 75)],
            sourceDescription: "hb.local"
        )
        let degradedPVE = ProxmoxSnapshot(
            nodeName: "pve-01",
            cpuPercent: 20,
            cpuCores: 8,
            memoryUsedBytes: 100,
            memoryTotalBytes: 200,
            uptimeSeconds: 1000,
            containers: [],
            zfsPools: [
                ZFSPoolStatus(name: "tank", health: .degraded, sizeBytes: 1000, allocBytes: 500, freeBytes: 500)
            ]
        )

        // Online ARM shows opticaldisc.fill + 42%
        let onlineARM = MenuBarStatusResolver.resolve(
            defaultSymbolName: "server.rack",
            showBackupModule: true,
            offloadState: .idle,
            showRipperModule: true,
            ripperSnapshot: activeRip,
            isRipperOffline: false,
            showHandBrakeModule: true,
            handBrakeEnabled: true,
            handBrakeSnapshot: activeHB,
            isHandBrakeOffline: false,
            showProxmoxModule: true,
            proxmoxSnapshot: degradedPVE,
            isProxmoxOffline: false
        )
        #expect(onlineARM.symbolName == "opticaldisc.fill")
        #expect(onlineARM.badgeText == "42%")

        // ARM goes offline -> falls back to online HandBrake (75%)
        let armOffline = MenuBarStatusResolver.resolve(
            defaultSymbolName: "server.rack",
            showBackupModule: true,
            offloadState: .idle,
            showRipperModule: true,
            ripperSnapshot: activeRip,
            isRipperOffline: true,
            showHandBrakeModule: true,
            handBrakeEnabled: true,
            handBrakeSnapshot: activeHB,
            isHandBrakeOffline: false,
            showProxmoxModule: true,
            proxmoxSnapshot: degradedPVE,
            isProxmoxOffline: false
        )
        #expect(armOffline.symbolName == "film.fill")
        #expect(armOffline.badgeText == "75%")

        // HandBrake also goes offline -> falls back to online ZFS alert
        let mediaOffline = MenuBarStatusResolver.resolve(
            defaultSymbolName: "server.rack",
            showBackupModule: true,
            offloadState: .idle,
            showRipperModule: true,
            ripperSnapshot: activeRip,
            isRipperOffline: true,
            showHandBrakeModule: true,
            handBrakeEnabled: true,
            handBrakeSnapshot: activeHB,
            isHandBrakeOffline: true,
            showProxmoxModule: true,
            proxmoxSnapshot: degradedPVE,
            isProxmoxOffline: false
        )
        #expect(mediaOffline.symbolName == "exclamationmark.triangle.fill")
        #expect(mediaOffline.badgeText == nil)

        // All monitored modules offline -> resets strictly to default icon with nil badge
        let allOffline = MenuBarStatusResolver.resolve(
            defaultSymbolName: "server.rack",
            showBackupModule: true,
            offloadState: .idle,
            showRipperModule: true,
            ripperSnapshot: activeRip,
            isRipperOffline: true,
            showHandBrakeModule: true,
            handBrakeEnabled: true,
            handBrakeSnapshot: activeHB,
            isHandBrakeOffline: true,
            showProxmoxModule: true,
            proxmoxSnapshot: degradedPVE,
            isProxmoxOffline: true
        )
        #expect(allOffline.symbolName == "server.rack")
        #expect(allOffline.badgeText == nil)
    }

    @Test("Resolves SMB shortcut URLs with spaces and binds dropdown shares to single server")
    func resolvesSMBShortcutsAndSingleServerShares() throws {
        let singleShare = AdditionalShortcut(
            kind: .smb,
            title: "Backups",
            urlString: "smb://192.168.1.50/Backups/MacBook Air 2022",
            iconKind: .sfSymbol,
            symbolName: "externaldrive.fill"
        )
        #expect(singleShare.isSMBShortcut == true)
        #expect(singleShare.hasShareDropdown == false)
        #expect(singleShare.resolvedURL?.absoluteString == "smb://192.168.1.50/Backups/MacBook%20Air%202022")

        // Already-encoded %20 must not double-encode
        let preEncoded = AdditionalShortcut(
            kind: .smb,
            title: "Backups",
            urlString: "smb://192.168.1.50/Backups/MacBook%20Air%202022"
        )
        #expect(preEncoded.resolvedURL?.absoluteString == "smb://192.168.1.50/Backups/MacBook%20Air%202022")

        // Multi-share SMB server shortcut
        let nas = AdditionalShortcut(
            kind: .smb,
            title: "TrueNAS",
            urlString: "smb://user@truenas.local",
            iconKind: .sfSymbol,
            symbolName: "externaldrive.connected.to.line.below",
            smbShares: [
                ShortcutShareItem(name: "Media", sharePath: "Media/Movies"),
                ShortcutShareItem(name: "Mac Backups", sharePath: "/Backups/MacBook Air 2022")
            ]
        )
        #expect(nas.hasShareDropdown == true)
        let shares = nas.resolvedSMBShares
        #expect(shares.count == 2)
        #expect(shares[0].url.absoluteString == "smb://user@truenas.local/Media/Movies")
        #expect(shares[1].url.absoluteString == "smb://user@truenas.local/Backups/MacBook%20Air%202022")

        // Backward-compatible decoding of legacy web shortcut without `kind` or `smbShares`
        let legacyJSON = """
        {
          "title": "Jellyfin",
          "urlString": "https://jellyfin.local:8096",
          "iconKind": "favicon"
        }
        """
        let decoded = try JSONDecoder().decode(AdditionalShortcut.self, from: Data(legacyJSON.utf8))
        #expect(decoded.kind == .web)
        #expect(decoded.isSMBShortcut == false)
        #expect(decoded.smbShares.isEmpty)
    }

    @Test("Splits SMB share root and nested subdirectory components cleanly for NetFS mounting")
    func splitsSMBShareRootAndSubpath() throws {
        let nestedURL = try #require(AdditionalShortcut.resolveURL("smb://user@192.168.1.50/Backups/MacBook Air 2022/Music", defaultScheme: "smb"))
        let nestedSplit = try #require(SMBMountService.splitShareAndSubpath(from: nestedURL))
        #expect(nestedSplit.hasShareName == true)
        #expect(nestedSplit.shareRootURL.absoluteString == "smb://user@192.168.1.50/Backups")
        #expect(nestedSplit.subpathComponents == ["MacBook Air 2022", "Music"])

        let shareOnlyURL = try #require(AdditionalShortcut.resolveURL("smb://192.168.1.50/Media Library", defaultScheme: "smb"))
        let shareOnlySplit = try #require(SMBMountService.splitShareAndSubpath(from: shareOnlyURL))
        #expect(shareOnlySplit.hasShareName == true)
        #expect(shareOnlySplit.shareRootURL.absoluteString == "smb://192.168.1.50/Media%20Library")
        #expect(shareOnlySplit.subpathComponents.isEmpty)

        let bareServerURL = try #require(AdditionalShortcut.resolveURL("smb://truenas.local", defaultScheme: "smb"))
        let bareSplit = try #require(SMBMountService.splitShareAndSubpath(from: bareServerURL))
        #expect(bareSplit.hasShareName == false)
        #expect(bareSplit.shareRootURL.absoluteString == "smb://truenas.local")
        #expect(bareSplit.subpathComponents.isEmpty)

        // Auth failures trigger AllowUI fallback; unreachable host fails directly
        #expect(SMBMountService.shouldFallbackToAuthUI(status: EAUTH) == true)
        #expect(SMBMountService.shouldFallbackToAuthUI(status: EACCES) == true)
        #expect(SMBMountService.shouldFallbackToAuthUI(status: EHOSTUNREACH) == false)
    }
}
