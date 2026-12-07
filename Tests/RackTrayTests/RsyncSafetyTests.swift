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
            case .failed(let msg, _, _):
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

    @Test("Safely escapes SSH remote paths and SMB URLs containing spaces (and syncs folders with spaces)")
    func handlesPathsWithSpaces() async throws {
        // SSH remote paths with spaces get single-quoted for the remote shell (openrsync lacks --protect-args)
        #expect(
            RsyncCommandBuilder.escapeRemoteSSHDestination("root@192.168.1.5:/spiderman/root/MacBook Air 2022/")
                == "root@192.168.1.5:'/spiderman/root/MacBook Air 2022/'"
        )
        #expect(
            RsyncCommandBuilder.escapeRemoteSSHDestination("root@192.168.1.5:~/My Backups (2026)/")
                == "root@192.168.1.5:~/'My Backups (2026)/'"
        )
        // Already-escaped `\ ` is normalized cleanly without literal backslashes
        #expect(
            RsyncCommandBuilder.escapeRemoteSSHDestination("root@192.168.1.5:/mnt/MacBook\\ Air\\ 2022/")
                == "root@192.168.1.5:'/mnt/MacBook Air 2022/'"
        )

        // SMB share URLs with spaces percent-encode cleanly instead of returning nil
        var smbConfig = OffloadConfig(
            sourcePath: "~/Documents/Zen Backups",
            targetType: .ssh,
            destinationTarget: "root@192.168.1.5:/mnt/MacBook Air 2022/",
            sshMountSMBEnabled: true,
            sshSMBShareURL: "smb://192.168.1.5/spiderman/MacBook Air 2022"
        )
        #expect(smbConfig.resolvedSSHSMBURL?.absoluteString == "smb://192.168.1.5/spiderman/MacBook%20Air%202022")

        // Real local rsync with spaces in both source & destination directory names
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("racktray-spaces-\(UUID().uuidString)")
        let sourceDir = tempRoot.appendingPathComponent("Zen Backups")
        let destDir = tempRoot.appendingPathComponent("MacBook Air 2022")
        try fm.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        try "hello spaces".write(to: sourceDir.appendingPathComponent("My File.txt"), atomically: true, encoding: .utf8)

        smbConfig.targetType = .smb
        smbConfig.sourcePath = sourceDir.path
        smbConfig.destinationTarget = destDir.path + "/"

        let service = RsyncOffloadService()
        final class OutcomeBox: @unchecked Sendable {
            var completed = false
            var failedMessage: String?
        }
        let outcome = OutcomeBox()

        await service.runOffload(config: smbConfig) { event in
            switch event {
            case .completed: outcome.completed = true
            case .failed(let msg, _, _): outcome.failedMessage = msg
            default: break
            }
        }

        #expect(outcome.failedMessage == nil)
        #expect(outcome.completed == true)
        #expect(fm.fileExists(atPath: destDir.appendingPathComponent("My File.txt").path))
    }

    @Test("Builds --exclude rules, parses rsync trouble paths, and skips excluded directories cleanly")
    func handlesExcludesAndTroublePaths() async throws {
        // 1. Verify --exclude + --no-specials + --no-devices and deduplication
        let config = OffloadConfig(
            sourcePath: "/Users/testuser",
            targetType: .ssh,
            destinationTarget: "root@192.168.1.5:/mnt/backups/",
            excludePatterns: [
                "/Library/Application Support/CallHistoryTransactions/",
                ".DS_Store",
                ".DS_Store",
                "  "
            ]
        )
        let invocation = try RsyncCommandBuilder.build(config: config, validateFilesystem: false)
        #expect(invocation.arguments.contains("--no-specials"))
        #expect(invocation.arguments.contains("--no-devices"))
        #expect(invocation.arguments.contains("--exclude=/Library/Application Support/CallHistoryTransactions/"))
        #expect(invocation.arguments.filter { $0 == "--exclude=.DS_Store" }.count == 1)

        // 2. Verify relative exclude pattern normalization
        #expect(
            RsyncCommandBuilder.relativeExcludePattern(
                forPath: "/Users/testuser/Library/Application Support/CallHistoryTransactions",
                sourcePath: "/Users/testuser"
            ) == "/Library/Application Support/CallHistoryTransactions"
        )

        // 3. Verify macOS openrsync & GNU rsync stderr trouble path extraction
        let stderrSample = [
            "rsync(46286): warning: /Users/testuser/Library/Application Support/CallHistoryTransactions: unreadable directory: Operation not permitted",
            "rsync(46703): error: /Users/testuser/Documents/locked.db: open (2) in /Users/testuser: Permission denied",
            "rsync: [sender] opendir \"/Users/testuser/Library/Safari\" failed: Operation not permitted (1)",
            "file has vanished: \"/Users/testuser/Library/Caches/temp.dat\"",
            "rsync(46286): warning: child 46287 exited with status 23"
        ]
        let items = RsyncErrorParser.extractTroubleItems(fromStderrLines: stderrSample, sourcePath: "/Users/testuser")
        #expect(items.count == 4)
        #expect(items[0].pattern == "/Library/Application Support/CallHistoryTransactions")
        #expect(items[0].reason == "Operation not permitted")
        #expect(items[1].pattern == "/Documents/locked.db")
        #expect(items[1].reason == "Permission denied")
        #expect(items[2].pattern == "/Library/Safari")
        #expect(items[3].pattern == "/Library/Caches/temp.dat")

        // Prefer explicit error line over earlier non-fatal warning
        let bestMsg = RsyncErrorParser.bestFailureMessage(fromStderrLines: stderrSample, stdoutFallback: nil, exitStatus: 23)
        #expect(bestMsg.contains("locked.db"))

        // 4. Real local rsync with a chmod 000 directory -> detects skipped item, then passes cleanly once excluded
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("racktray-exclude-\(UUID().uuidString)")
        let sourceDir = tempRoot.appendingPathComponent("src")
        let lockedDir = sourceDir.appendingPathComponent("Library/CallHistory Transactions")
        let afterDir = sourceDir.appendingPathComponent("z_after")
        let destDir = tempRoot.appendingPathComponent("dst")

        try fm.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: afterDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
        try "secret".write(to: lockedDir.appendingPathComponent("db.sqlite"), atomically: true, encoding: .utf8)
        try "copied".write(to: afterDir.appendingPathComponent("ok.txt"), atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: lockedDir.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)
            try? fm.removeItem(at: tempRoot)
        }

        var localConfig = OffloadConfig(
            sourcePath: sourceDir.path,
            targetType: .smb,
            destinationTarget: destDir.path + "/"
        )

        final class RunResultBox: @unchecked Sendable {
            var completed = false
            var skipped: [RsyncSkippedItem] = []
            var failedMessage: String?
        }

        // First run: detects locked folder as skipped item while still syncing other files
        let service = RsyncOffloadService()
        let firstRun = RunResultBox()
        await service.runOffload(config: localConfig) { event in
            switch event {
            case .completed(_, _, let skipped):
                firstRun.completed = true
                firstRun.skipped = skipped
            case .failed(let msg, _, _):
                firstRun.failedMessage = msg
            default:
                break
            }
        }
        #expect(firstRun.failedMessage == nil)
        #expect(firstRun.completed == true)
        #expect(firstRun.skipped.contains(where: { $0.pattern == "/Library/CallHistory Transactions" }))
        #expect(fm.fileExists(atPath: destDir.appendingPathComponent("z_after/ok.txt").path))

        // Second run: after excluding the detected trouble pattern, exits cleanly with zero skipped items
        localConfig.excludePatterns = firstRun.skipped.map(\.pattern)
        let secondRun = RunResultBox()
        await service.runOffload(config: localConfig) { event in
            switch event {
            case .completed(_, _, let skipped):
                secondRun.completed = true
                secondRun.skipped = skipped
            case .failed(let msg, _, _):
                secondRun.failedMessage = msg
            default:
                break
            }
        }
        #expect(secondRun.failedMessage == nil)
        #expect(secondRun.completed == true)
        #expect(secondRun.skipped.isEmpty)
    }
}
