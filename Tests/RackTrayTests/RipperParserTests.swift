import Foundation
import Testing
@testable import RackTrayCore

@Suite("Disc Ripper Parser & Completion Detection")
struct RipperParserTests {
    @Test("Parses ARM JSON joblist dictionary format")
    func parsesARMJobListJSON() throws {
        let json = """
        {
          "success": true,
          "results": {
            "0": {
              "job_id": "77",
              "title": "The Matrix",
              "disctype": "bluray",
              "status": "transcoding",
              "stage": "HandBrake H.265",
              "progress": "54.2",
              "eta": "00:18:10"
            }
          }
        }
        """

        let jobs = try RipperParser.parseARMJSON(Data(json.utf8))
        #expect(jobs.count == 1)
        #expect(jobs[0].id == "77")
        #expect(jobs[0].title == "The Matrix")
        #expect(jobs[0].discType == "BLURAY")
        #expect(jobs[0].stage == .transcoding)
        #expect(jobs[0].progressPercent == 54.2)
        #expect(jobs[0].eta == "00:18:10")
    }

    @Test("Parses HandBrakeCLI encoding progress and completion lines from log")
    func parsesHandBrakeLog() {
        let activeLog = """
        [INFO] Disc title: Interstellar
        [INFO] Detected Blu-ray structure
        Encoding: task 1 of 1, 64.25 % (142.3 fps, avg 138.1 fps, ETA 00h08m12s)
        """

        let activeJobs = RipperParser.parseLogContent(activeLog, sourcePath: "/tmp/arm.log")
        #expect(activeJobs.count == 1)
        #expect(activeJobs[0].title == "Interstellar")
        #expect(activeJobs[0].discType == "BLU-RAY")
        #expect(activeJobs[0].stage == .transcoding)
        #expect(activeJobs[0].progressPercent == 64.25)
        #expect(activeJobs[0].fps == 142.3)
        #expect(activeJobs[0].eta == "00h08m12s")

        let finishedLog = activeLog + "\nEncode done!\nHandBrake has exited."
        let finishedJobs = RipperParser.parseLogContent(finishedLog, sourcePath: "/tmp/arm.log")
        #expect(finishedJobs.count == 1)
        #expect(finishedJobs[0].stage == .completed)
        #expect(finishedJobs[0].progressPercent == 100.0)
    }

    @Test("Fires completion event once when an active job finishes or disappears from active list")
    func detectsRipCompletionTransitions() async {
        let service = RipperMonitorService()

        let activeJob = RipJob(id: "job-1", title: "Blade Runner 2049", discType: "BLU-RAY", stage: .transcoding, progressPercent: 80)
        let firstEvents = await service.evaluateCompletions(from: [activeJob])
        #expect(firstEvents.isEmpty)

        // Job transitions to completed
        let doneJob = RipJob(id: "job-1", title: "Blade Runner 2049", discType: "BLU-RAY", stage: .completed, progressPercent: 100)
        let secondEvents = await service.evaluateCompletions(from: [doneJob])
        #expect(secondEvents.count == 1)
        #expect(secondEvents[0].title == "Blade Runner 2049")

        // Polling again with the same completed job must NOT re-fire
        let duplicateEvents = await service.evaluateCompletions(from: [doneJob])
        #expect(duplicateEvents.isEmpty)

        // Also verify active -> vanished from ARM joblist fires once
        let secondActive = RipJob(id: "job-2", title: "Arrival", discType: "DVD", stage: .ripping, progressPercent: 95)
        _ = await service.evaluateCompletions(from: [secondActive])
        let vanishedEvents = await service.evaluateCompletions(from: [])
        #expect(vanishedEvents.count == 1)
        #expect(vanishedEvents[0].title == "Arrival")
    }

    @Test("Parses jlesage/handbrake Docker multi-job log and resets when new encode begins")
    func parsesJlesageHandBrakeDockerLog() {
        let log = """
        [autovideoconverter] Starting conversion of '/watch/Old_Movie.mkv' (/watch/Old_Movie.mkv)...
        Encoding: task 1 of 1, 99.80 % (110.2 fps, avg 108.4 fps, ETA 00h00m01s)
        [autovideoconverter] Conversion ended successfully.
        [autovideoconverter] Starting conversion of '/watch/Dune_Part_Two.mkv' (/watch/Dune_Part_Two.mkv)...
        Encoding: task 1 of 1, 52.40 % (134.8 fps, avg 129.1 fps, ETA 00h14m05s)
        """

        let jobs = RipperParser.parseLogContent(log, sourcePath: "hb-ssh:pve/handbrake")
        #expect(jobs.count == 1)
        #expect(jobs[0].title == "Dune_Part_Two")
        #expect(jobs[0].stage == .transcoding)
        #expect(jobs[0].progressPercent == 52.40)
        #expect(jobs[0].fps == 134.8)
        #expect(jobs[0].eta == "00h14m05s")

        let completedLog = log + "\n[autovideoconverter] Conversion ended successfully."
        let finishedJobs = RipperParser.parseLogContent(completedLog, sourcePath: "hb-ssh:pve/handbrake")
        #expect(finishedJobs.count == 1)
        #expect(finishedJobs[0].stage == .completed)
        #expect(finishedJobs[0].progressPercent == 100.0)
    }

    @Test("Builds safe SSH/Docker HandBrake invocation for container logs and remote log files")
    func buildsHandBrakeSSHInvocations() throws {
        let dockerConfig = HandBrakeConfig(
            enabled: true,
            mode: .sshDocker,
            sshTarget: "root@192.168.1.10",
            sshPort: 2222,
            sshIdentityFile: "~/.ssh/id_ed25519",
            dockerContainerName: "handbrake",
            remoteLogPath: ""
        )

        let dockerInvocation = try HandBrakeMonitorService.buildSSHInvocation(config: dockerConfig)
        #expect(dockerInvocation.executablePath == "/usr/bin/ssh")
        #expect(dockerInvocation.arguments.contains("BatchMode=yes"))
        #expect(dockerInvocation.arguments.contains("ConnectTimeout=5"))
        #expect(dockerInvocation.arguments.contains("-p"))
        #expect(dockerInvocation.arguments.contains("2222"))
        #expect(dockerInvocation.arguments.contains("root@192.168.1.10"))
        #expect(dockerInvocation.arguments.last == "docker logs --tail 500 'handbrake' 2>&1")
        #expect(dockerInvocation.sourceDescription == "192.168.1.10/handbrake")

        var remoteLogConfig = dockerConfig
        remoteLogConfig.remoteLogPath = "/mnt/appdata/handbrake/log/hb/conversion.log"
        let logInvocation = try HandBrakeMonitorService.buildSSHInvocation(config: remoteLogConfig)
        #expect(logInvocation.arguments.last == "tail -n 500 '/mnt/appdata/handbrake/log/hb/conversion.log'")
        #expect(logInvocation.sourceDescription == "192.168.1.10:conversion.log")
    }

    @Test("Issue #1: Parses jlesage/handbrake autovideoconverter 'Encoding <file>: task' progress and survives log rollover")
    func parsesJlesageAutoVideoConverterProgressAndRollover() {
        // Real jlesage/docker-handbrake format after Starting conversion scrolled past the tail window
        let rolledOverLog = """
        [xvnc] Connections: accepted: 127.0.0.1::48120
        [autovideoconverter] Encoding /watch/Open Season- Scared Silly (2015).mkv: task 1 of 1, 10.40 % (90.05 fps, avg 90.13 fps, ETA 00h20m15s)
        [autovideoconverter] Encoding /watch/Open Season- Scared Silly (2015).mkv: task 1 of 1, 61.42 % (128.25 fps, avg 85.06 fps, ETA 00h09m27s)
        """

        let jobs = RipperParser.parseLogContent(rolledOverLog, sourcePath: "hb-ssh:pve/handbrake")
        #expect(jobs.count == 1)
        #expect(jobs[0].title == "Open Season- Scared Silly (2015)")
        #expect(jobs[0].stage == .transcoding)
        #expect(jobs[0].progressPercent == 61.42)
        #expect(jobs[0].fps == 128.25)
        #expect(jobs[0].eta == "00h09m27s")

        // Verify filenames containing colons also parse cleanly
        let colonFilenameLog = """
        [autovideoconverter] Encoding /watch/Dune: Part Two (2024).mkv: task 1 of 1, 48.10 % (95.40 fps, avg 91.20 fps, ETA 00h14m05s)
        """
        let colonJobs = RipperParser.parseLogContent(colonFilenameLog, sourcePath: "hb-ssh:pve/handbrake")
        #expect(colonJobs.count == 1)
        #expect(colonJobs[0].title == "Dune: Part Two (2024)")
        #expect(colonJobs[0].stage == .transcoding)
        #expect(colonJobs[0].progressPercent == 48.10)
        #expect(colonJobs[0].fps == 95.40)
        #expect(colonJobs[0].eta == "00h14m05s")
    }

    @Test("Parses abcde Audio CD ripping, encoding, tagging, and completion logs")
    func parsesABCDEAudioCDProgress() {
        let rippingLog = """
        [INFO] ARM: Starting abcde for audio CD
        Grabbing entire CD - tracks: 01 02 03 04 05 06 07 08 09 10
        Selected: #1 (Daft Punk / Discovery)
        Grabbing track 04: Harder, Better, Faster, Stronger...
        """

        let ripJobs = RipperParser.parseLogContent(rippingLog, sourcePath: "/home/arm/logs/music.log")
        #expect(ripJobs.count == 1)
        #expect(ripJobs[0].title == "Daft Punk / Discovery")
        #expect(ripJobs[0].discType == "CD")
        #expect(ripJobs[0].stage == .ripping)
        #expect(ripJobs[0].progressPercent == 24.0) // 4/10 * 60%
        #expect(ripJobs[0].detailLine == "Track 4/10 · Harder, Better, Faster, Stronger")

        let encodingLog = rippingLog + "\nEncoding track 5 of 10: Crescendolls..."
        let encodeJobs = RipperParser.parseLogContent(encodingLog, sourcePath: "/home/arm/logs/music.log")
        #expect(encodeJobs.count == 1)
        #expect(encodeJobs[0].stage == .encoding)
        #expect(encodeJobs[0].progressPercent == 39.0) // 4/10 * 60% + 5/10 * 30%
        #expect(encodeJobs[0].detailLine == "Track 5/10 · Crescendolls")

        let taggingLog = encodingLog + "\nTagging track 8 of 10: Superheroes..."
        let tagJobs = RipperParser.parseLogContent(taggingLog, sourcePath: "/home/arm/logs/music.log")
        #expect(tagJobs.count == 1)
        #expect(tagJobs[0].stage == .tagging)
        #expect(tagJobs[0].progressPercent == 47.0) // 24 + 15 + 8
        #expect(tagJobs[0].detailLine == "Track 8/10 · Superheroes")

        let doneLog = taggingLog + "\nFinished."
        let doneJobs = RipperParser.parseLogContent(doneLog, sourcePath: "/home/arm/logs/music.log")
        #expect(doneJobs.count == 1)
        #expect(doneJobs[0].stage == .completed)
        #expect(doneJobs[0].progressPercent == 100.0)
    }

    @Test("Extracts logfile field from ARM JSON joblist for abcde enrichment")
    func extractsARMJobLogfile() throws {
        let json = """
        {
          "success": true,
          "results": {
            "0": {
              "job_id": "88",
              "title": "No Title",
              "disctype": "music",
              "status": "ripping",
              "progress": "0",
              "logfile": "music_1700000000.log"
            }
          }
        }
        """
        let jobs = try RipperParser.parseARMJSON(Data(json.utf8))
        #expect(jobs.count == 1)
        #expect(jobs[0].discType == "MUSIC")
        #expect(jobs[0].logfile == "music_1700000000.log")
    }
}
