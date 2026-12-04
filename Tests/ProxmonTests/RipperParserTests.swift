import Foundation
import Testing
@testable import ProxmonCore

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
}
