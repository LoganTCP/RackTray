import Foundation
import Testing
@testable import RackTrayCore

@Suite("Automatic App Updates")
struct AppUpdateTests {
    @Test("Parses and compares semantic versions accurately")
    func parsesAndComparesVersions() {
        #expect(AppVersion(parsing: "v1.5.0") == AppVersion(major: 1, minor: 5, patch: 0))
        #expect(AppVersion(parsing: "1.4.1") == AppVersion(major: 1, minor: 4, patch: 1))
        #expect(AppVersion(parsing: "2.0") == AppVersion(major: 2, minor: 0, patch: 0))
        #expect(AppVersion(parsing: "1.5.0-beta.1")?.prerelease == "beta.1")
        #expect(AppVersion(parsing: "not-a-version") == nil)

        let v141 = AppVersion(parsing: "1.4.1")!
        let v150Beta = AppVersion(parsing: "1.5.0-beta.1")!
        let v150 = AppVersion(parsing: "1.5.0")!
        let v1100 = AppVersion(parsing: "1.10.0")!

        #expect(v141 < v150Beta)
        #expect(v150Beta < v150)
        #expect(v150 < v1100)
        #expect(!(v150 < v150))
    }

    @Test("Parses GitHub Releases JSON, prefers universal DMG, and enforces trusted HTTPS URLs")
    func parsesGitHubReleaseMetadata() throws {
        let json = """
        {
          "tag_name": "v1.6.0",
          "name": "RackTray v1.6.0 — Next Release",
          "body": "### Highlights\\n- New feature A\\n- Bug fix B",
          "html_url": "https://github.com/LoganTCP/RackTray/releases/tag/v1.6.0",
          "published_at": "2026-12-08T15:30:00Z",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "RackTray-v1.6.0-arm64.dmg",
              "browser_download_url": "https://github.com/LoganTCP/RackTray/releases/download/v1.6.0/RackTray-v1.6.0-arm64.dmg",
              "size": 5200000
            },
            {
              "name": "RackTray-v1.6.0-macos-universal.dmg",
              "browser_download_url": "https://github.com/LoganTCP/RackTray/releases/download/v1.6.0/RackTray-v1.6.0-macos-universal.dmg",
              "size": 7400000
            },
            {
              "name": "RackTray-v1.6.0-macos-universal.dmg.sha256",
              "browser_download_url": "https://github.com/LoganTCP/RackTray/releases/download/v1.6.0/RackTray-v1.6.0-macos-universal.dmg.sha256",
              "size": 102
            }
          ]
        }
        """

        let release = try AppUpdateService.parseReleaseJSON(Data(json.utf8))
        #expect(release != nil)
        #expect(release?.version == AppVersion(major: 1, minor: 6, patch: 0))
        #expect(release?.dmgFileName == "RackTray-v1.6.0-macos-universal.dmg")
        #expect(release?.sha256DownloadURL?.lastPathComponent == "RackTray-v1.6.0-macos-universal.dmg.sha256")
        #expect(release?.releaseNotes.contains("New feature A") == true)
        #expect(release?.publishedAt != nil)

        // Drafts and prereleases are ignored
        let prereleaseJSON = json.replacingOccurrences(of: "\"prerelease\": false", with: "\"prerelease\": true")
        #expect(try AppUpdateService.parseReleaseJSON(Data(prereleaseJSON.utf8)) == nil)

        // Untrusted non-GitHub download URLs are rejected
        let untrustedJSON = json.replacingOccurrences(
            of: "https://github.com/LoganTCP/RackTray/releases/download/v1.6.0/RackTray-v1.6.0-macos-universal.dmg",
            with: "http://evil.example.com/RackTray.dmg"
        )
        #expect(throws: AppUpdateError.self) {
            _ = try AppUpdateService.parseReleaseJSON(Data(untrustedJSON.utf8))
        }
    }

    @Test("Parses shasum output and computes exact SHA-256 digest of a file")
    func verifiesSHA256Helpers() throws {
        let sampleLine = "2CF24DBA5FB0A30E26E83B2AC5B9E29E1B161E5C1FA7425E73043362938B9824  RackTray-v1.5.0-macos-universal.dmg\n"
        let parsed = AppUpdateService.parseSHA256Checksum(sampleLine)
        #expect(parsed == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
        #expect(AppUpdateService.parseSHA256Checksum("invalid short text") == nil)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("racktray-sha-test-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tempFile) }
        try Data("hello".utf8).write(to: tempFile)

        let actual = try AppUpdateService.sha256Hex(ofFileAt: tempFile)
        #expect(actual == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
    }
}
