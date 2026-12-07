import CryptoKit
import Foundation

public enum AppUpdateError: LocalizedError, Sendable, Equatable {
    case invalidResponse
    case httpError(Int)
    case noCompatibleAsset
    case untrustedDownloadURL(String)
    case checksumMismatch(expected: String, actual: String)
    case notRunningFromAppBundle
    case installLocationNotWritable(String)
    case mountFailed(String)
    case appBundleMissingInDMG
    case bundleIdentifierMismatch(String)
    case copyFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "GitHub returned an unexpected update response."
        case .httpError(let code):
            return "Update check failed with HTTP \(code)."
        case .noCompatibleAsset:
            return "No macOS .dmg installer was found in the latest GitHub release."
        case .untrustedDownloadURL(let url):
            return "Blocked untrusted download URL: \(url)"
        case .checksumMismatch:
            return "Downloaded installer failed SHA-256 integrity verification."
        case .notRunningFromAppBundle:
            return "Direct install requires running from RackTray.app (not `swift run`)."
        case .installLocationNotWritable(let path):
            return "RackTray does not have write permission for \(path). Download and drag RackTray.app manually."
        case .mountFailed(let detail):
            return "Could not mount update disk image: \(detail)"
        case .appBundleMissingInDMG:
            return "RackTray.app was not found inside the downloaded disk image."
        case .bundleIdentifierMismatch(let found):
            return "Refused to install app with unexpected bundle identifier: \(found)"
        case .copyFailed(let detail):
            return "Could not stage updated RackTray.app: \(detail)"
        }
    }
}

public enum AppUpdateProgressEvent: Sendable {
    case downloading(progress: Double?, status: String)
    case installing(status: String)
}

/// Checks GitHub Releases for newer RackTray versions, verifies SHA-256 checksums,
/// mounts the universal `.dmg`, stages `RackTray.app`, and swaps + relaunches seamlessly.
public actor AppUpdateService {
    public static let releasesAPIEndpoint = URL(string: "https://api.github.com/repos/LoganTCP/RackTray/releases/latest")!
    public static let expectedBundleIdentifier = "com.racktray.hud"

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 300
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: - Validation & Parsing Helpers

    public static func isTrustedGitHubURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return false
        }
        return host == "github.com" ||
            host == "api.github.com" ||
            host.hasSuffix(".github.com") ||
            host.hasSuffix(".githubusercontent.com")
    }

    public static func parseSHA256Checksum(_ text: String) -> String? {
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let token = trimmed.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
            if token.count == 64 && token.allSatisfy({ $0.isHexDigit }) {
                return token.lowercased()
            }
        }
        return nil
    }

    public static func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func parseReleaseJSON(_ data: Data) throws -> AppUpdateRelease? {
        let dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
        if dto.draft == true || dto.prerelease == true {
            return nil
        }
        guard let version = AppVersion(parsing: dto.tagName) else {
            return nil
        }
        guard let htmlURL = URL(string: dto.htmlURL), isTrustedGitHubURL(htmlURL) else {
            throw AppUpdateError.untrustedDownloadURL(dto.htmlURL)
        }

        // Prefer universal macOS DMG, fall back to any .dmg asset
        let dmgAssets = dto.assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        guard let dmgAsset = dmgAssets.first(where: { $0.name.lowercased().contains("universal") })
            ?? dmgAssets.first else {
            throw AppUpdateError.noCompatibleAsset
        }

        guard let dmgURL = URL(string: dmgAsset.browserDownloadURL), isTrustedGitHubURL(dmgURL) else {
            throw AppUpdateError.untrustedDownloadURL(dmgAsset.browserDownloadURL)
        }

        let shaAsset = dto.assets.first(where: { $0.name.lowercased() == "\(dmgAsset.name.lowercased()).sha256" })
            ?? dto.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg.sha256") })
        let shaURL: URL?
        if let shaAsset, let parsed = URL(string: shaAsset.browserDownloadURL), isTrustedGitHubURL(parsed) {
            shaURL = parsed
        } else {
            shaURL = nil
        }

        let publishedDate: Date?
        if let publishedStr = dto.publishedAt {
            let iso = ISO8601DateFormatter()
            publishedDate = iso.date(from: publishedStr)
        } else {
            publishedDate = nil
        }

        let cleanTitle = (dto.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "RackTray v\(version.description)"

        return AppUpdateRelease(
            version: version,
            tagName: dto.tagName,
            title: cleanTitle,
            releaseNotes: (dto.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            htmlURL: htmlURL,
            dmgDownloadURL: dmgURL,
            dmgFileName: dmgAsset.name,
            dmgSizeBytes: dmgAsset.size,
            sha256DownloadURL: shaURL,
            publishedAt: publishedDate
        )
    }

    // MARK: - Check for Update

    public func checkForUpdate(
        currentVersion: AppVersion,
        apiURL: URL = AppUpdateService.releasesAPIEndpoint
    ) async throws -> AppUpdateRelease? {
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("RackTray/\(currentVersion.description)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw AppUpdateError.httpError(http.statusCode)
        }

        guard let latest = try Self.parseReleaseJSON(data) else {
            return nil
        }
        return latest.version > currentVersion ? latest : nil
    }

    // MARK: - Download, Verify & Install

    public func downloadAndInstall(
        release: AppUpdateRelease,
        targetAppBundleURL: URL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier,
        onProgress: @escaping @Sendable (AppUpdateProgressEvent) -> Void
    ) async throws {
        guard targetAppBundleURL.pathExtension.lowercased() == "app" else {
            throw AppUpdateError.notRunningFromAppBundle
        }

        let fm = FileManager.default
        let targetParent = targetAppBundleURL.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: targetParent.path) else {
            throw AppUpdateError.installLocationNotWritable(targetParent.path)
        }

        guard Self.isTrustedGitHubURL(release.dmgDownloadURL) else {
            throw AppUpdateError.untrustedDownloadURL(release.dmgDownloadURL.absoluteString)
        }

        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("racktray-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        var shouldCleanupStaging = true
        defer {
            if shouldCleanupStaging {
                try? fm.removeItem(at: stagingDir)
            }
        }

        let dmgURL = stagingDir.appendingPathComponent(release.dmgFileName)

        // 1. Download DMG with streaming progress
        onProgress(.downloading(progress: 0.0, status: "Downloading \(release.dmgFileName)…"))
        var request = URLRequest(url: release.dmgDownloadURL)
        request.setValue("RackTray/\(release.version.description)", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw AppUpdateError.httpError(http.statusCode)
        }

        let expectedBytes = http.expectedContentLength > 0 ? http.expectedContentLength : (release.dmgSizeBytes ?? -1)
        fm.createFile(atPath: dmgURL.path, contents: nil)
        let writeHandle = try FileHandle(forWritingTo: dmgURL)
        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var receivedBytes: Int64 = 0
        var lastReportedBytes: Int64 = 0

        do {
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count >= 65_536 {
                    try writeHandle.write(contentsOf: buffer)
                    receivedBytes += Int64(buffer.count)
                    buffer.removeAll(keepingCapacity: true)
                    if receivedBytes - lastReportedBytes >= 131_072 {
                        lastReportedBytes = receivedBytes
                        let progress = expectedBytes > 0 ? min(Double(receivedBytes) / Double(expectedBytes), 1.0) : nil
                        let status = Self.formatDownloadStatus(received: receivedBytes, expected: expectedBytes)
                        onProgress(.downloading(progress: progress, status: status))
                    }
                }
            }
            if !buffer.isEmpty {
                try writeHandle.write(contentsOf: buffer)
                receivedBytes += Int64(buffer.count)
                buffer.removeAll()
            }
            try writeHandle.close()
        } catch {
            try? writeHandle.close()
            throw error
        }

        onProgress(.downloading(progress: 1.0, status: "Download complete"))

        // 2. Verify SHA-256 checksum if published alongside the DMG
        if let shaURL = release.sha256DownloadURL {
            onProgress(.installing(status: "Verifying SHA-256 checksum…"))
            var shaReq = URLRequest(url: shaURL)
            shaReq.setValue("RackTray/\(release.version.description)", forHTTPHeaderField: "User-Agent")
            let (shaData, shaResp) = try await session.data(for: shaReq)
            if let shaHTTP = shaResp as? HTTPURLResponse, (200...299).contains(shaHTTP.statusCode),
               let shaText = String(data: shaData, encoding: .utf8),
               let expectedHash = Self.parseSHA256Checksum(shaText) {
                let actualHash = try Self.sha256Hex(ofFileAt: dmgURL)
                guard actualHash == expectedHash else {
                    throw AppUpdateError.checksumMismatch(expected: expectedHash, actual: actualHash)
                }
            }
        }

        // 3. Mount DMG read-only at an isolated temp mountpoint
        onProgress(.installing(status: "Extracting RackTray.app…"))
        let mountDir = stagingDir.appendingPathComponent("mount", isDirectory: true)
        try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)

        let attachResult = try await Self.runSubprocess(
            executable: "/usr/bin/hdiutil",
            arguments: ["attach", "-nobrowse", "-readonly", "-noverify", "-noautoopen", "-mountpoint", mountDir.path, dmgURL.path]
        )
        guard attachResult.exitCode == 0 else {
            throw AppUpdateError.mountFailed(attachResult.stderr.isEmpty ? attachResult.stdout : attachResult.stderr)
        }

        var isMounted = true
        defer {
            if isMounted {
                let pathToDetach = mountDir.path
                Task.detached {
                    _ = try? await Self.runSubprocess(executable: "/usr/bin/hdiutil", arguments: ["detach", pathToDetach, "-quiet"])
                }
            }
        }

        // Find RackTray.app inside the mounted volume
        let mountedAppURL = try Self.locateAppBundle(in: mountDir)
        let stagedAppURL = stagingDir.appendingPathComponent("RackTray.app", isDirectory: true)

        let copyResult = try await Self.runSubprocess(
            executable: "/usr/bin/ditto",
            arguments: [mountedAppURL.path, stagedAppURL.path]
        )
        guard copyResult.exitCode == 0 else {
            throw AppUpdateError.copyFailed(copyResult.stderr.isEmpty ? copyResult.stdout : copyResult.stderr)
        }

        // Detach DMG before launching helper
        let detachResult = try await Self.runSubprocess(
            executable: "/usr/bin/hdiutil",
            arguments: ["detach", mountDir.path, "-quiet"]
        )
        if detachResult.exitCode != 0 {
            _ = try? await Self.runSubprocess(
                executable: "/usr/bin/hdiutil",
                arguments: ["detach", mountDir.path, "-force", "-quiet"]
            )
        }
        isMounted = false

        // Clear quarantine attribute if present so ad-hoc signed bundle relaunches smoothly
        _ = try? await Self.runSubprocess(
            executable: "/usr/bin/xattr",
            arguments: ["-dr", "com.apple.quarantine", stagedAppURL.path]
        )

        // 4. Spawn detached replacer & relaunch script, then hand off stagingDir cleanup to it
        onProgress(.installing(status: "Installing v\(release.version.description) and relaunching…"))
        try Self.launchDetachedInstallHelper(
            currentPID: currentPID,
            stagedAppURL: stagedAppURL,
            targetAppURL: targetAppBundleURL,
            stagingDir: stagingDir
        )
        shouldCleanupStaging = false
    }

    private static func formatDownloadStatus(received: Int64, expected: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        let got = formatter.string(fromByteCount: received)
        if expected > 0 {
            let total = formatter.string(fromByteCount: expected)
            return "Downloading \(got) of \(total)…"
        }
        return "Downloading \(got)…"
    }

    private static func locateAppBundle(in mountDir: URL) throws -> URL {
        let fm = FileManager.default
        let direct = mountDir.appendingPathComponent("RackTray.app", isDirectory: true)
        let candidate: URL
        if fm.fileExists(atPath: direct.path) {
            candidate = direct
        } else if let contents = try? fm.contentsOfDirectory(at: mountDir, includingPropertiesForKeys: nil),
                  let found = contents.first(where: { $0.pathExtension.lowercased() == "app" }) {
            candidate = found
        } else {
            throw AppUpdateError.appBundleMissingInDMG
        }

        let plistURL = candidate.appendingPathComponent("Contents/Info.plist")
        if let plistData = try? Data(contentsOf: plistURL),
           let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
           let bundleID = plist["CFBundleIdentifier"] as? String {
            guard bundleID == expectedBundleIdentifier else {
                throw AppUpdateError.bundleIdentifierMismatch(bundleID)
            }
        }
        return candidate
    }

    private static func launchDetachedInstallHelper(
        currentPID: Int32,
        stagedAppURL: URL,
        targetAppURL: URL,
        stagingDir: URL
    ) throws {
        // Safely waits for the running app to exit, swaps the bundle with rollback on error,
        // relaunches RackTray, and deletes the temporary staging folder.
        let script = """
        OLD_PID="$1"
        STAGED_APP="$2"
        TARGET_APP="$3"
        STAGING_DIR="$4"
        BACKUP_APP="${STAGING_DIR}/Previous.app"

        # Wait up to 20s for current RackTray process to exit cleanly
        ATTEMPTS=0
        while kill -0 "${OLD_PID}" 2>/dev/null && [ "${ATTEMPTS}" -lt 100 ]; do
            sleep 0.2
            ATTEMPTS=$((ATTEMPTS + 1))
        done

        rm -rf "${BACKUP_APP}"
        if [ -d "${TARGET_APP}" ]; then
            mv "${TARGET_APP}" "${BACKUP_APP}" || exit 1
        fi

        if /usr/bin/ditto "${STAGED_APP}" "${TARGET_APP}"; then
            /usr/bin/open -n "${TARGET_APP}" >/dev/null 2>&1 || /usr/bin/open "${TARGET_APP}" >/dev/null 2>&1
            sleep 1
            rm -rf "${STAGING_DIR}"
        else
            if [ -d "${BACKUP_APP}" ]; then
                mv "${BACKUP_APP}" "${TARGET_APP}"
            fi
            rm -rf "${STAGING_DIR}"
            exit 1
        fi
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            script,
            "racktray-updater",
            String(currentPID),
            stagedAppURL.path,
            targetAppURL.path,
            stagingDir.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    private struct SubprocessResult: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private static func runSubprocess(executable: String, arguments: [String]) async throws -> SubprocessResult {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            process.terminationHandler = { proc in
                let outData = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data()
                let errData = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
                let stdout = String(decoding: outData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let stderr = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: SubprocessResult(exitCode: proc.terminationStatus, stdout: stdout, stderr: stderr))
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

private struct GitHubReleaseDTO: Decodable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: String
    let publishedAt: String?
    let draft: Bool?
    let prerelease: Bool?
    let assets: [GitHubAssetDTO]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case publishedAt = "published_at"
        case draft
        case prerelease
        case assets
    }
}

private struct GitHubAssetDTO: Decodable {
    let name: String
    let browserDownloadURL: String
    let size: Int64?

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }
}
