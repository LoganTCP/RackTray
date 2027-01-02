import CoreGraphics
import Foundation
import Testing
@testable import RackTrayCore

@Suite("Engram, Multi-Instance & Already-Mounted SMB (v1.7.0)")
struct EngramAndMultiInstanceTests {
    @Test("Parses Engram /api/jobs and enriches TV episode + remaining episodes from /titles")
    func parsesEngramJobsAndTitles() throws {
        let jobsJSON = """
        [
          {
            "id": 14,
            "drive_id": "/dev/sr0",
            "volume_label": "THE_OFFICE_S1_D1",
            "content_type": "tv",
            "detected_title": "The Office",
            "detected_season": 1,
            "tmdb_name": "The Office",
            "state": "ripping",
            "current_speed": "2.4x",
            "eta_seconds": 680,
            "progress_percent": 48.2,
            "current_title": 2,
            "total_titles": 6
          },
          {
            "id": 15,
            "drive_id": "/dev/sr1",
            "volume_label": "BAND_OF_BROTHERS_D2",
            "content_type": "tv",
            "detected_title": "Band of Brothers",
            "state": "review_needed",
            "current_speed": "0.0x",
            "eta_seconds": 0,
            "progress_percent": 0.0,
            "review_reason": "Low-confidence match on 2 tracks"
          }
        ]
        """

        let titlesJSON = """
        [
          { "title_index": 0, "is_selected": true, "state": "completed", "matched_episode": "S01E01", "is_extra": false },
          { "title_index": 1, "is_selected": true, "state": "completed", "matched_episode": "S01E02", "is_extra": false },
          { "title_index": 2, "is_selected": true, "state": "ripping", "matched_episode": "S01E03", "is_extra": false },
          { "title_index": 3, "is_selected": true, "state": "pending", "matched_episode": null, "is_extra": false },
          { "title_index": 4, "is_selected": true, "state": "pending", "matched_episode": null, "is_extra": false },
          { "title_index": 5, "is_selected": true, "state": "queued", "matched_episode": null, "is_extra": false },
          { "title_index": 6, "is_selected": false, "state": "skipped", "matched_episode": null, "is_extra": false },
          { "title_index": 7, "is_selected": true, "state": "pending", "matched_episode": null, "is_extra": true }
        ]
        """

        let jobs = try EngramParser.parseJobsJSON(Data(jobsJSON.utf8))
        #expect(jobs.count == 2)

        let titles = try EngramParser.parseTitlesJSON(Data(titlesJSON.utf8))
        let enriched = EngramParser.enrichJob(jobs[0], with: titles)

        #expect(enriched.id == "14")
        #expect(enriched.title == "The Office (S01)")
        #expect(enriched.contentType == .tv)
        #expect(enriched.stage == .ripping)
        #expect(enriched.progressPercent == 48.2)
        #expect(enriched.speed == "2.4x")
        #expect(enriched.formattedETA == "11m20s")
        #expect(enriched.currentEpisode == "S01E03")
        // 3 remaining non-extra selected titles after the currently ripping title (indices 3, 4, 5)
        #expect(enriched.remainingEpisodesCount == 3)

        let reviewJob = jobs[1]
        #expect(reviewJob.stage == .reviewNeeded)
        #expect(reviewJob.stage.needsAttention == true)
        #expect(reviewJob.reviewReason == "Low-confidence match on 2 tracks")
        #expect(reviewJob.speed == nil)
    }

    @Test("Parses Engram Loguru output with ANSI escapes, job=<id>, episode, and speed")
    func parsesEngramLoguruOutput() {
        let logText = """
        \u{001B}[32m2026-04-01 20:10:01\u{001B}[0m | INFO     | \u{001B}[35mjob=42\u{001B}[0m | app.services.job_manager:start:88 - detected_title: Severance
        \u{001B}[32m2026-04-01 20:10:05\u{001B}[0m | INFO     | \u{001B}[35mjob=42\u{001B}[0m | app.services.job_state_machine:transition:44 - state -> ripping
        \u{001B}[32m2026-04-01 20:11:12\u{001B}[0m | INFO     | \u{001B}[35mjob=42\u{001B}[0m | app.ripper:progress:120 - Extracting title 3 of 7 (S02E05) 62.5% at 2.6x
        """

        let jobs = EngramParser.parseLoguruContent(logText, sourcePath: "engram.log")
        #expect(jobs.count == 1)
        let job = jobs[0]
        #expect(job.id == "42")
        #expect(job.title == "Severance")
        #expect(job.contentType == .tv)
        #expect(job.stage == .ripping)
        #expect(job.currentEpisode == "S02E05")
        #expect(job.currentTitle == 3)
        #expect(job.totalTitles == 7)
        #expect(job.remainingEpisodesCount == 4)
        #expect(job.progressPercent == 62.5)
        #expect(job.speed == "2.6x")
    }

    @Test("Builds safe Engram SSH/Docker invocation and fires Review Needed and Completion once")
    func engramSSHAndTransitions() async throws {
        let dockerInst = EngramInstanceConfig(
            name: "NAS Engram",
            enabled: true,
            mode: .sshDocker,
            sshTarget: "root@192.168.1.30",
            sshPort: 2222,
            dockerContainerName: "engram"
        )
        let inv = try EngramMonitorService.buildSSHInvocation(instance: dockerInst)
        #expect(inv.executablePath == "/usr/bin/ssh")
        #expect(inv.arguments.contains("BatchMode=yes"))
        #expect(inv.arguments.contains("-p"))
        #expect(inv.arguments.contains("2222"))
        #expect(inv.arguments.last == "docker logs --tail 500 'engram' 2>&1")
        #expect(dockerInst.resolvedWebGUIURL?.absoluteString == "http://192.168.1.30:8000")

        let service = EngramMonitorService()
        let active = EngramJob(id: "7", title: "Andor (S01)", contentType: .tv, stage: .ripping, progressPercent: 55)
        let t1 = await service.evaluateTransitions(for: dockerInst.id, from: [active])
        #expect(t1.completed.isEmpty)
        #expect(t1.reviewNeeded.isEmpty)

        // Transition into review_needed fires review notification once
        let review = EngramJob(id: "7", title: "Andor (S01)", contentType: .tv, stage: .reviewNeeded, reviewReason: "Check track 3")
        let t2 = await service.evaluateTransitions(for: dockerInst.id, from: [review])
        #expect(t2.reviewNeeded.count == 1)
        #expect(t2.reviewNeeded[0].reason == "Check track 3")

        // Second poll still in review_needed does not duplicate notification
        let t3 = await service.evaluateTransitions(for: dockerInst.id, from: [review])
        #expect(t3.reviewNeeded.isEmpty)

        // Resumes organizing -> completes fires completion once
        let organizing = EngramJob(id: "7", title: "Andor (S01)", contentType: .tv, stage: .organizing, progressPercent: 95)
        _ = await service.evaluateTransitions(for: dockerInst.id, from: [organizing])
        let done = EngramJob(id: "7", title: "Andor (S01)", contentType: .tv, stage: .completed, progressPercent: 100)
        let t4 = await service.evaluateTransitions(for: dockerInst.id, from: [done])
        #expect(t4.completed.count == 1)
        #expect(t4.completed[0].title == "Andor (S01)")
    }

    @Test("Matches already-mounted SMB shares before invoking NetFS and resolves nested subpaths")
    func matchesAlreadyMountedSMBShare() throws {
        let mounted = [
            MountedSMBVolume(
                mountURL: URL(fileURLWithPath: "/Volumes/Backups", isDirectory: true),
                remountingURL: URL(string: "smb://logan@nas.local/Backups")!
            ),
            MountedSMBVolume(
                mountURL: URL(fileURLWithPath: "/Volumes/Media", isDirectory: true),
                remountingURL: URL(string: "smb://logan@192.168.1.50:445/Media")!
            )
        ]

        // Case-insensitive host + share + nested subpath match
        let req1 = try #require(SMBMountService.splitShareAndSubpath(from: URL(string: "smb://NAS.LOCAL/backups/MacBook%20Air")!))
        let match1 = SMBMountService.matchMountedVolume(for: req1, mountedVolumes: mounted)
        #expect(match1?.path == "/Volumes/Backups")

        // Explicit port 445 matches nil/445
        let req2 = try #require(SMBMountService.splitShareAndSubpath(from: URL(string: "smb://logan@192.168.1.50/media")!))
        let match2 = SMBMountService.matchMountedVolume(for: req2, mountedVolumes: mounted)
        #expect(match2?.path == "/Volumes/Media")

        // Different user does NOT mistakenly reuse another account's mount
        let reqDifferentUser = try #require(SMBMountService.splitShareAndSubpath(from: URL(string: "smb://guest@nas.local/Backups")!))
        #expect(SMBMountService.matchMountedVolume(for: reqDifferentUser, mountedVolumes: mounted) == nil)

        // Different share does NOT match
        let reqOtherShare = try #require(SMBMountService.splitShareAndSubpath(from: URL(string: "smb://nas.local/Photos")!))
        #expect(SMBMountService.matchMountedVolume(for: reqOtherShare, mountedVolumes: mounted) == nil)

        // Subpath resolution falls back to root if missing, resolves existing nested dir if present
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("racktray-smb-\(UUID().uuidString)", isDirectory: true)
        let nested = tmpRoot.appendingPathComponent("MacBook Air", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let resolvedExisting = SMBMountService.resolveSubpath(["MacBook Air"], under: tmpRoot)
        #expect(resolvedExisting.path == nested.path)

        let resolvedMissing = SMBMountService.resolveSubpath(["DoesNotExist"], under: tmpRoot)
        #expect(resolvedMissing.path == tmpRoot.path)
    }

    @Test("Migrates v1.6.x single-instance config.json cleanly into v1.7.0 multi-instance arrays & Keychain fallback")
    func migratesLegacySingleInstanceToMultiInstance() throws {
        let legacyJSON = """
        {
          "proxmoxHostURL": "https://192.168.1.10:8006",
          "ripperMode": "http",
          "ripperEndpointURL": "http://192.168.1.20:8080/json?mode=joblist",
          "handBrake": {
            "enabled": true,
            "mode": "ssh_docker",
            "sshTarget": "root@192.168.1.10",
            "dockerContainerName": "handbrake-movies"
          },
          "offload": {
            "sourcePath": "/Users/test/Documents",
            "targetType": "ssh",
            "destinationTarget": "root@192.168.1.5:/mnt/backups/"
          }
        }
        """

        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.armInstances.count == 1)
        #expect(decoded.armInstances[0].id == ARMInstanceConfig.legacyMigratedID)
        #expect(decoded.armInstances[0].endpointURL == "http://192.168.1.20:8080/json?mode=joblist")

        #expect(decoded.handBrakeInstances.count == 1)
        #expect(decoded.handBrakeInstances[0].id == HandBrakeInstanceConfig.legacyMigratedID)
        #expect(decoded.handBrakeInstances[0].dockerContainerName == "handbrake-movies")

        #expect(decoded.backupProfiles.count == 1)
        #expect(decoded.backupProfiles[0].id == BackupProfileConfig.legacyMigratedID)
        #expect(decoded.backupProfiles[0].config.sourcePath == "/Users/test/Documents")

        #expect(decoded.engramInstances.isEmpty)
        #expect(decoded.showEngramModule == false)

        // Verify per-instance Keychain storage + legacy fallback
        let memorySecrets = InMemorySecretStore()
        let store = SettingsStore(
            configFileURL: FileManager.default.temporaryDirectory.appendingPathComponent("cfg-\(UUID().uuidString).json"),
            secretStore: memorySecrets
        )
        try store.saveRipperAPIKey("legacy-arm-secret")
        let loadedFallback = try store.loadARMAPIKey(for: ARMInstanceConfig.legacyMigratedID, fallbackToLegacy: true)
        #expect(loadedFallback == "legacy-arm-secret")

        let secondEngramID = UUID()
        try store.saveEngramAPIKey("engram-token-123", for: secondEngramID)
        #expect(try store.loadEngramAPIKey(for: secondEngramID) == "engram-token-123")
    }

    @Test("Resolves menu bar status across multiple instances including Engram active and Review Needed")
    func multiInstanceMenuBarStatus() {
        let engramActive = EngramSnapshot(
            jobs: [EngramJob(id: "1", title: "Severance", contentType: .tv, stage: .ripping, progressPercent: 52.4)],
            sourceDescription: "engram.local"
        )
        let engramReview = EngramSnapshot(
            jobs: [EngramJob(id: "2", title: "The Office", contentType: .tv, stage: .reviewNeeded, reviewReason: "Check track")],
            sourceDescription: "nas-engram.local"
        )

        // Active Engram rip displays opticaldisc + percentage
        let activeStatus = MenuBarStatusResolver.resolveMultiInstance(
            defaultSymbolName: "server.rack",
            showBackupModule: true,
            backupStates: [.idle, .idle],
            showRipperModule: true,
            ripperStates: [(snapshot: nil, isOffline: false)],
            showEngramModule: true,
            engramStates: [(snapshot: engramActive, isOffline: false)],
            showHandBrakeModule: false,
            handBrakeStates: [],
            showProxmoxModule: false,
            proxmoxSnapshot: nil,
            isProxmoxOffline: false
        )
        #expect(activeStatus.symbolName == "opticaldisc.fill")
        #expect(activeStatus.badgeText == "52%")

        // Engram review_needed surfaces Review badge when no rip/encode/backup is running
        let reviewStatus = MenuBarStatusResolver.resolveMultiInstance(
            defaultSymbolName: "server.rack",
            showBackupModule: true,
            backupStates: [.idle],
            showRipperModule: true,
            ripperStates: [],
            showEngramModule: true,
            engramStates: [(snapshot: engramReview, isOffline: false)],
            showHandBrakeModule: false,
            handBrakeStates: [],
            showProxmoxModule: false,
            proxmoxSnapshot: nil,
            isProxmoxOffline: false
        )
        #expect(reviewStatus.symbolName == "exclamationmark.circle.fill")
        #expect(reviewStatus.badgeText == "Review")

        // When Engram goes offline, resets cleanly to default symbol
        let offlineStatus = MenuBarStatusResolver.resolveMultiInstance(
            defaultSymbolName: "server.rack",
            showBackupModule: false,
            backupStates: [],
            showRipperModule: false,
            ripperStates: [],
            showEngramModule: true,
            engramStates: [(snapshot: engramActive, isOffline: true)],
            showHandBrakeModule: false,
            handBrakeStates: [],
            showProxmoxModule: false,
            proxmoxSnapshot: nil,
            isProxmoxOffline: false
        )
        #expect(offlineStatus.symbolName == "server.rack")
        #expect(offlineStatus.badgeText == nil)
    }

    @Test("Keeps Desktop Widget proportionally anchored across MacBook and 4K monitor displays")
    func relativeDesktopWidgetPositioning() throws {
        let widgetSize = CGSize(width: 360, height: 178)
        let macBookVisible = CGRect(x: 0, y: 60, width: 1440, height: 815)
        let monitor4KVisible = CGRect(x: 0, y: 70, width: 2560, height: 1340)

        // Placed 24pt from top-right on MacBook
        let macTopRight = DesktopWidgetPositioning.defaultTopRightOrigin(forSize: widgetSize, inVisibleFrame: macBookVisible, margin: 24)
        let macFrame = CGRect(origin: macTopRight, size: widgetSize)
        let rel = DesktopWidgetPositioning.normalizedPosition(forFrame: macFrame, inVisibleFrame: macBookVisible)
        #expect(rel.relativeX > 0.95)
        #expect(rel.relativeY > 0.95)

        // Switching to a much taller 4K monitor keeps widget near the top-right (NOT halfway down!)
        let on4K = DesktopWidgetPositioning.resolvedOrigin(
            forSize: widgetSize,
            inVisibleFrame: monitor4KVisible,
            relativeX: rel.relativeX,
            relativeY: rel.relativeY
        )
        let topGap4K = monitor4KVisible.maxY - (on4K.y + widgetSize.height)
        let rightGap4K = monitor4KVisible.maxX - (on4K.x + widgetSize.width)
        #expect(topGap4K >= 0 && topGap4K < 60)
        #expect(rightGap4K >= 0 && rightGap4K < 60)

        // Round-tripping back to MacBook restores the exact original coordinates
        let backOnMac = DesktopWidgetPositioning.resolvedOrigin(
            forSize: widgetSize,
            inVisibleFrame: macBookVisible,
            relativeX: rel.relativeX,
            relativeY: rel.relativeY
        )
        #expect(abs(backOnMac.x - macTopRight.x) <= 1.0)
        #expect(abs(backOnMac.y - macTopRight.y) <= 1.0)

        // Center placement stays centered across display resolutions
        let center4K = DesktopWidgetPositioning.resolvedOrigin(
            forSize: widgetSize,
            inVisibleFrame: monitor4KVisible,
            relativeX: 0.5,
            relativeY: 0.5
        )
        let center4KFrame = CGRect(origin: center4K, size: widgetSize)
        #expect(abs(center4KFrame.midX - monitor4KVisible.midX) <= 1.0)
        #expect(abs(center4KFrame.midY - monitor4KVisible.midY) <= 1.0)

        // Legacy DesktopWidgetConfig without relativeX/relativeY decodes cleanly
        let legacyWidgetJSON = #"{"enabled":true,"size":"medium","floatOnTop":false,"locked":false,"originX":1056,"originY":660}"#
        let decoded = try JSONDecoder().decode(DesktopWidgetConfig.self, from: Data(legacyWidgetJSON.utf8))
        #expect(decoded.enabled == true)
        #expect(decoded.originX == 1056)
        #expect(decoded.relativeX == nil)
        #expect(decoded.relativeY == nil)
    }
}
