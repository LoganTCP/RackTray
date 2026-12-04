import Foundation

public enum RsyncConfigError: LocalizedError, Equatable, Sendable {
    case missingSource
    case missingDestination
    case sourceDoesNotExist(String)
    case smbVolumeNotMounted(String)
    case binaryNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .missingSource:
            return "Please configure a local source folder in Settings."
        case .missingDestination:
            return "Please configure a remote SSH or SMB destination in Settings."
        case .sourceDoesNotExist(let path):
            return "Source folder does not exist: \(path)"
        case .smbVolumeNotMounted(let volumePath):
            return "SMB volume is not mounted: \(volumePath)"
        case .binaryNotFound(let binary):
            return "rsync binary not found at \(binary)"
        }
    }
}

public struct RsyncInvocation: Sendable, Equatable {
    public let executablePath: String
    public let arguments: [String]

    public var humanReadableCommand: String {
        ([executablePath] + arguments).map { arg in
            arg.contains(" ") ? "\"\(arg)\"" : arg
        }.joined(separator: " ")
    }

    public init(executablePath: String, arguments: [String]) {
        self.executablePath = executablePath
        self.arguments = arguments
    }
}

public enum RsyncCommandBuilder {
    /// Forbidden flags that could delete files at the destination or source.
    private static let forbiddenFlagPrefixes: [String] = [
        "--delete",
        "--del",
        "--remove-source-files",
        "--remove-sent-files"
    ]

    /// Builds a strict one-way `rsync -avh --progress` command (explicitly WITHOUT `--delete`).
    public static func build(
        config: OffloadConfig,
        extraArguments: [String] = [],
        validateFilesystem: Bool = true
    ) throws -> RsyncInvocation {
        let rawSource = config.sourcePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDest = config.destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !rawSource.isEmpty else { throw RsyncConfigError.missingSource }
        guard !rawDest.isEmpty else { throw RsyncConfigError.missingDestination }

        let expandedSource = NSString(string: rawSource).expandingTildeInPath
        let expandedDest = config.targetType == .smb
            ? NSString(string: rawDest).expandingTildeInPath
            : rawDest

        let binary = config.rsyncBinaryPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "/usr/bin/rsync"
            : config.rsyncBinaryPath.trimmingCharacters(in: .whitespacesAndNewlines)

        if validateFilesystem {
            let fm = FileManager.default
            guard fm.fileExists(atPath: binary) else {
                throw RsyncConfigError.binaryNotFound(binary)
            }
            guard fm.fileExists(atPath: expandedSource) else {
                throw RsyncConfigError.sourceDoesNotExist(expandedSource)
            }
            if config.targetType == .smb, expandedDest.hasPrefix("/Volumes/") {
                let components = expandedDest.split(separator: "/")
                if components.count >= 2 {
                    let volumeRoot = "/Volumes/\(components[1])"
                    if !fm.fileExists(atPath: volumeRoot) {
                        throw RsyncConfigError.smbVolumeNotMounted(volumeRoot)
                    }
                }
            }
        }

        // Core safe one-way flags: archive, verbose, human-readable, live progress. Never --delete.
        var args: [String] = ["-avh", "--progress"]

        // Defensive filter in case extraArguments are ever supplied
        let safeExtras = sanitizeArguments(extraArguments)
        args.append(contentsOf: safeExtras)

        // Configure SSH transport if non-default port or explicit identity key is set
        if config.targetType == .ssh {
            let port = config.sshPort
            let identity = NSString(string: config.sshIdentityFile.trimmingCharacters(in: .whitespacesAndNewlines))
                .expandingTildeInPath
            var sshParts: [String] = ["ssh"]
            if port > 0 && port != 22 {
                sshParts.append("-p")
                sshParts.append(String(port))
            }
            if !identity.isEmpty {
                sshParts.append("-i")
                if identity.contains(" ") {
                    sshParts.append("'\(identity.replacingOccurrences(of: "'", with: "'\\''"))'")
                } else {
                    sshParts.append(identity)
                }
            }
            if sshParts.count > 1 {
                args.append("-e")
                args.append(sshParts.joined(separator: " "))
            }
        }

        // Apply trailing slash semantics cleanly when syncing folder contents
        let normalizedSource: String
        if config.preserveTrailingSlash && !expandedSource.hasSuffix("/") {
            normalizedSource = expandedSource + "/"
        } else {
            normalizedSource = expandedSource
        }

        args.append(normalizedSource)
        args.append(expandedDest)

        return RsyncInvocation(executablePath: binary, arguments: args)
    }

    public static func sanitizeArguments(_ args: [String]) -> [String] {
        args.filter { arg in
            let lowered = arg.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lowered.isEmpty { return false }
            for forbidden in forbiddenFlagPrefixes {
                if lowered == forbidden || lowered.hasPrefix(forbidden + "=") || lowered.hasPrefix(forbidden + "-") {
                    return false
                }
            }
            return true
        }
    }
}
