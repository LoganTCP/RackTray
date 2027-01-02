import Foundation
import NetFS

public enum SMBMountError: LocalizedError, Sendable, Equatable {
    case invalidSMBURL(String)
    case cancelled
    case mountFailed(code: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidSMBURL(let raw):
            return "Invalid SMB share URL: \(raw)"
        case .cancelled:
            return "Connection cancelled."
        case .mountFailed(let code, let message):
            return "Could not mount SMB share (\(code)): \(message)"
        }
    }
}

public struct SMBShareSplit: Sendable, Equatable {
    /// Share-level URL (e.g. `smb://user@host/Backups`), or bare server URL (`smb://user@host`) if no share path is present.
    public let shareRootURL: URL
    /// Optional nested subdirectory components inside the share (e.g. `["MacBook Air 2022"]`).
    public let subpathComponents: [String]
    /// True when a specific share name was provided in the URL path.
    public let hasShareName: Bool

    public init(shareRootURL: URL, subpathComponents: [String], hasShareName: Bool) {
        self.shareRootURL = shareRootURL
        self.subpathComponents = subpathComponents
        self.hasShareName = hasShareName
    }
}

public struct MountedSMBVolume: Sendable, Equatable {
    /// Local volume mount point (e.g. `file:///Volumes/Backups`).
    public let mountURL: URL
    /// macOS `volumeURLForRemountingKey` value (e.g. `smb://user@host/Backups`).
    public let remountingURL: URL

    public init(mountURL: URL, remountingURL: URL) {
        self.mountURL = mountURL
        self.remountingURL = remountingURL
    }
}

/// Mounts SMB network shares using macOS's native `NetFS` framework (`NetFSMountURLAsync`)
/// so saved macOS Login Keychain credentials authenticate silently without triggering
/// Finder's repeated "Connect to Server" confirmation dialog.
/// Before mounting, checks if the share is already mounted locally and opens it immediately.
public actor SMBMountService {
    public init() {}

    /// Splits `smb://[user@]host[:port]/Share/Subdir/Leaf` into the mountable share root
    /// (`smb://[user@]host[:port]/Share`) plus relative subdirectory components (`["Subdir", "Leaf"]`).
    public static func splitShareAndSubpath(from url: URL) -> SMBShareSplit? {
        guard url.scheme?.lowercased() == "smb",
              let host = url.host, !host.isEmpty else {
            return nil
        }

        let rawComponents = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        var comps = URLComponents()
        comps.scheme = "smb"
        comps.user = url.user
        comps.password = url.password
        comps.host = host
        comps.port = url.port

        if let shareName = rawComponents.first {
            comps.path = "/\(shareName)"
            guard let shareURL = comps.url else { return nil }
            let subpaths = Array(rawComponents.dropFirst())
            return SMBShareSplit(shareRootURL: shareURL, subpathComponents: subpaths, hasShareName: true)
        } else {
            guard let serverURL = comps.url else { return nil }
            return SMBShareSplit(shareRootURL: serverURL, subpathComponents: [], hasShareName: false)
        }
    }

    /// Matches a requested SMB share against a list of currently mounted network volumes.
    /// Pure helper exposed for deterministic unit testing.
    public static func matchMountedVolume(
        for split: SMBShareSplit,
        mountedVolumes: [MountedSMBVolume]
    ) -> URL? {
        guard split.hasShareName else { return nil }
        guard let targetHost = normalizedHost(split.shareRootURL.host),
              let targetShare = shareName(from: split.shareRootURL) else {
            return nil
        }

        let targetPort = split.shareRootURL.port
        let targetUser = split.shareRootURL.user?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        for volume in mountedVolumes {
            guard volume.remountingURL.scheme?.lowercased() == "smb",
                  let volHost = normalizedHost(volume.remountingURL.host),
                  volHost == targetHost,
                  let volShare = shareName(from: volume.remountingURL),
                  volShare == targetShare else {
                continue
            }

            // Port match: nil and standard SMB port 445 are equivalent
            let effectiveTargetPort = targetPort ?? 445
            let effectiveVolPort = volume.remountingURL.port ?? 445
            if effectiveTargetPort != effectiveVolPort {
                continue
            }

            // Username match: if the target explicitly specifies a user and the mounted URL
            // also exposes a user, require them to match so different-account mounts aren't confused.
            if let tUser = targetUser, !tUser.isEmpty,
               let vUser = volume.remountingURL.user?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !vUser.isEmpty,
               tUser != vUser {
                continue
            }

            return volume.mountURL
        }

        return nil
    }

    /// Resolves nested subdirectory components inside a mounted volume root, falling back to
    /// the volume root if the nested path does not exist on disk.
    public static func resolveSubpath(
        _ subpathComponents: [String],
        under rootMountURL: URL,
        fileManager: FileManager = .default
    ) -> URL {
        guard !subpathComponents.isEmpty else { return rootMountURL }
        var candidate = rootMountURL
        for part in subpathComponents {
            candidate.appendPathComponent(part, isDirectory: true)
        }
        return fileManager.fileExists(atPath: candidate.path) ? candidate : rootMountURL
    }

    /// Resolves an SMB URL to a local `/Volumes/...` URL ready to open in Finder.
    /// If the SMB share is already mounted locally, returns its existing volume/subpath immediately
    /// without invoking NetFS; otherwise mounts via `NetFSMountURLAsync`.
    public func mountAndResolveLocalURL(for smbURL: URL) async throws -> URL {
        guard let split = Self.splitShareAndSubpath(from: smbURL) else {
            throw SMBMountError.invalidSMBURL(smbURL.absoluteString)
        }

        // Fast path: if macOS already has this SMB share mounted, open the volume/subpath directly.
        if split.hasShareName, let existingMount = findAlreadyMountedVolume(for: split) {
            return Self.resolveSubpath(split.subpathComponents, under: existingMount)
        }

        // When a specific share is named, try silent Keychain auth first (`NoUI`) so macOS
        // auto-connects immediately with saved Login Keychain credentials and zero dialogs.
        // If credentials aren't saved or need user input, fall back seamlessly to `AllowUI`.
        let mountPaths: [String]
        if split.hasShareName {
            do {
                mountPaths = try await runNetFSMount(url: split.shareRootURL, uiOption: kNAUIOptionNoUI as String)
            } catch SMBMountError.mountFailed(let code, _) where Self.shouldFallbackToAuthUI(status: code) {
                mountPaths = try await runNetFSMount(url: split.shareRootURL, uiOption: kNAUIOptionAllowUI as String)
            }
        } else {
            // Bare server URL (`smb://host`) needs macOS's native share-selection sheet.
            mountPaths = try await runNetFSMount(url: split.shareRootURL, uiOption: kNAUIOptionAllowUI as String)
        }

        guard let rootMountPath = mountPaths.first, !rootMountPath.isEmpty else {
            throw SMBMountError.mountFailed(code: -1, message: "No mount point returned by macOS.")
        }

        let rootURL = URL(fileURLWithPath: rootMountPath, isDirectory: true)
        return Self.resolveSubpath(split.subpathComponents, under: rootURL)
    }

    private func findAlreadyMountedVolume(for split: SMBShareSplit) -> URL? {
        let keys: [URLResourceKey] = [.volumeURLForRemountingKey, .volumeIsLocalKey]
        guard let volumeURLs = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return nil
        }

        var mountedSMB: [MountedSMBVolume] = []
        for volURL in volumeURLs {
            guard let values = try? volURL.resourceValues(forKeys: Set(keys)) else { continue }
            if values.volumeIsLocal == true { continue }
            guard let remountURL = values.volumeURLForRemounting else { continue }
            mountedSMB.append(MountedSMBVolume(mountURL: volURL, remountingURL: remountURL))
        }

        return Self.matchMountedVolume(for: split, mountedVolumes: mountedSMB)
    }

    private static func normalizedHost(_ raw: String?) -> String? {
        guard var host = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else {
            return nil
        }
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        return host.isEmpty ? nil : host
    }

    private static func shareName(from url: URL) -> String? {
        let components = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let first = components.first else { return nil }
        let decoded = first.removingPercentEncoding ?? first
        let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Status codes where silent `NoUI` mount failed due to missing/rejected credentials
    /// (rather than an unreachable host), so falling back to `AllowUI` lets macOS prompt once.
    public static func shouldFallbackToAuthUI(status: Int32) -> Bool {
        switch status {
        case EPERM, EACCES, EAUTH, ENEEDAUTH, EAGAIN, ENOTSUP, -6600, -5014, -5023:
            return true
        default:
            return false
        }
    }

    private func runNetFSMount(url: URL, uiOption: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            let openOptions = NSMutableDictionary()
            openOptions[kNAUIOptionKey as String] = uiOption

            let mountOptions = NSMutableDictionary()
            mountOptions[kNetFSSoftMountKey as String] = true

            var requestID: AsyncRequestID?
            let queue = DispatchQueue.global(qos: .userInitiated)
            let userCF: CFString? = url.user.map { $0 as CFString }
            let passwordCF: CFString? = url.password.map { $0 as CFString }

            let startStatus = NetFSMountURLAsync(
                url as CFURL,
                nil,
                userCF,
                passwordCF,
                openOptions,
                mountOptions,
                &requestID,
                queue
            ) { status, _, mountpoints in
                if status == 0 {
                    let paths = (mountpoints as? [String]) ?? []
                    continuation.resume(returning: paths)
                } else if status == ECANCELED || status == -128 {
                    continuation.resume(throwing: SMBMountError.cancelled)
                } else {
                    let message = Self.describeMountError(status)
                    continuation.resume(throwing: SMBMountError.mountFailed(code: status, message: message))
                }
            }

            if startStatus != 0 {
                if startStatus == ECANCELED || startStatus == -128 {
                    continuation.resume(throwing: SMBMountError.cancelled)
                } else {
                    continuation.resume(throwing: SMBMountError.mountFailed(
                        code: startStatus,
                        message: Self.describeMountError(startStatus)
                    ))
                }
            }
        }
    }

    private static func describeMountError(_ code: Int32) -> String {
        switch code {
        case EHOSTUNREACH, EHOSTDOWN, ENETUNREACH:
            return "Server is unreachable."
        case ETIMEDOUT:
            return "Connection timed out."
        case ECONNREFUSED:
            return "Connection refused by server."
        case EAUTH, ENEEDAUTH, EACCES, EPERM:
            return "Authentication failed or permission denied."
        case ENOENT:
            return "Share not found on server."
        default:
            if code > 0, let cStr = strerror(code) {
                return String(cString: cStr)
            }
            return "macOS NetFS error \(code)."
        }
    }
}
