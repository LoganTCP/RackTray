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

/// Mounts SMB network shares using macOS's native `NetFS` framework (`NetFSMountURLAsync`)
/// so saved macOS Login Keychain credentials authenticate silently without triggering
/// Finder's repeated "Connect to Server" confirmation dialog.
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

    /// Mounts an SMB share via `NetFSMountURLAsync` and returns the local `/Volumes/...` URL
    /// (including any nested subdirectory inside the share) ready to open in Finder.
    public func mountAndResolveLocalURL(for smbURL: URL) async throws -> URL {
        guard let split = Self.splitShareAndSubpath(from: smbURL) else {
            throw SMBMountError.invalidSMBURL(smbURL.absoluteString)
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

        var targetURL = URL(fileURLWithPath: rootMountPath, isDirectory: true)
        if !split.subpathComponents.isEmpty {
            var candidate = targetURL
            for part in split.subpathComponents {
                candidate.appendPathComponent(part, isDirectory: true)
            }
            if FileManager.default.fileExists(atPath: candidate.path) {
                targetURL = candidate
            }
        }
        return targetURL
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
