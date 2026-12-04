import Foundation
import Testing
@testable import RackTrayCore

@Suite("One-Way Rsync Safety & Progress Parsing")
struct RsyncSafetyTests {
    @Test("Builds rsync -avh --progress command and strictly forbids --delete")
    func enforcesOneWayWithoutDelete() throws {
        let config = OffloadConfig(
            sourcePath: "/Users/logan/Music/Projects",
            targetType: .ssh,
            destinationTarget: "logan@nas.local:/mnt/tank/music/",
            sshPort: 2222,
            sshIdentityFile: "~/.ssh/id_ed25519",
            rsyncBinaryPath: "/usr/bin/rsync",
            preserveTrailingSlash: true
        )

        // Attempt to sneak destructive flags into extraArguments
        let invocation = try RsyncCommandBuilder.build(
            config: config,
            extraArguments: ["--delete", "--delete-after", "--del", "--remove-source-files", "--partial"],
            validateFilesystem: false
        )

        #expect(invocation.executablePath == "/usr/bin/rsync")
        #expect(invocation.arguments.contains("-avh"))
        #expect(invocation.arguments.contains("--progress"))
        #expect(invocation.arguments.contains("--partial"))
        #expect(invocation.arguments.contains("-e"))
        #expect(invocation.arguments.last == "logan@nas.local:/mnt/tank/music/")

        // Assert zero destructive flags exist anywhere in arguments
        for arg in invocation.arguments {
            let lower = arg.lowercased()
            #expect(!lower.contains("--delete"))
            #expect(lower != "--del")
            #expect(!lower.contains("--remove-source-files"))
        }
    }

    @Test("Parses carriage-return delimited openrsync progress output")
    func parsesRsyncProgressStream() {
        var parser = RsyncProgressParser()
        _ = parser.ingest("building file list ... done\nAlbum/01 - Track.flac\n")
        let mid = parser.ingest("        12.40M  45%   42.50MB/s    0:00:02\r")
        #expect(mid.currentFile == "Album/01 - Track.flac")
        #expect(mid.filePercent == 45.0)
        #expect(mid.transferRate == "42.50MB/s")
        #expect(mid.eta == "0:00:02")
        #expect(mid.filesTransferredCount == 0)

        let done = parser.ingest("        27.55M 100%   51.10MB/s    0:00:00 (xfr#1, to-chk=0/1)\n")
        #expect(done.filePercent == 100.0)
        #expect(done.filesTransferredCount == 1)
    }

    @Test("Runs a real local one-way rsync and preserves extra files at destination (no --delete)")
    func executesRealOneWayRsyncSafely() async throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("racktray-rsync-test-\(UUID().uuidString)")
        let sourceDir = tempRoot.appendingPathComponent("src")
        let destDir = tempRoot.appendingPathComponent("dst")

        try fm.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let sourceFile = sourceDir.appendingPathComponent("song.txt")
        try "master track audio bytes".write(to: sourceFile, atomically: true, encoding: .utf8)

        // Pre-existing file at destination that MUST NOT be deleted
        let preservedDestFile = destDir.appendingPathComponent("keep-me-forever.txt")
        try "existing backup".write(to: preservedDestFile, atomically: true, encoding: .utf8)

        let config = OffloadConfig(
            sourcePath: sourceDir.path,
            targetType: .smb,
            destinationTarget: destDir.path + "/",
            rsyncBinaryPath: "/usr/bin/rsync",
            preserveTrailingSlash: true
        )

        let service = RsyncOffloadService()
        final class OutcomeBox: @unchecked Sendable {
            var completed = false
            var failedMessage: String?
        }
        let outcome = OutcomeBox()

        await service.runOffload(config: config) { event in
            switch event {
            case .completed:
                outcome.completed = true
            case .failed(let msg):
                outcome.failedMessage = msg
            default:
                break
            }
        }

        #expect(outcome.failedMessage == nil)
        #expect(outcome.completed == true)
        #expect(fm.fileExists(atPath: destDir.appendingPathComponent("song.txt").path))
        #expect(fm.fileExists(atPath: preservedDestFile.path))
    }
}
