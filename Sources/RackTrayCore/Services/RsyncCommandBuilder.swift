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
        try buildInvocation(
            config: config,
            allowServerCleanup: false,
            extraArguments: extraArguments,
            validateFilesystem: validateFilesystem
        )
    }

    /// Builds an explicit one-time server cleanup command (`rsync --delete --delete-excluded`)
    /// while preserving all `--exclude` patterns on the Mac side so protected folders never abort
    /// and stale server copies of removed or excluded items are cleaned up.
    /// Never allows `--remove-source-files` or `--remove-sent-files`.
    public static func buildCleanupSync(
        config: OffloadConfig,
        extraArguments: [String] = [],
        validateFilesystem: Bool = true
    ) throws -> RsyncInvocation {
        try buildInvocation(
            config: config,
            allowServerCleanup: true,
            extraArguments: extraArguments,
            validateFilesystem: validateFilesystem
        )
    }

    private static func buildInvocation(
        config: OffloadConfig,
        allowServerCleanup: Bool,
        extraArguments: [String],
        validateFilesystem: Bool
    ) throws -> RsyncInvocation {
        let rawSource = config.sourcePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDest = config.destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !rawSource.isEmpty else { throw RsyncConfigError.missingSource }
        guard !rawDest.isEmpty else { throw RsyncConfigError.missingDestination }

        let expandedSource = NSString(string: rawSource).expandingTildeInPath
        let expandedDest: String
        if config.targetType == .smb {
            expandedDest = NSString(string: rawDest).expandingTildeInPath
        } else {
            expandedDest = Self.escapeRemoteSSHDestination(rawDest)
        }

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

        // Core safe one-way flags: archive, verbose, human-readable, live progress,
        // and skip special files/sockets/device nodes that often abort backups of `~`.
        // Deletion flags are ONLY added via the explicit `buildCleanupSync(...)` entry point.
        var args: [String] = ["-avh", "--progress", "--no-specials", "--no-devices"]
        if allowServerCleanup {
            args.append("--delete")
            args.append("--delete-excluded")
        }

        // User-configured exclude patterns (skip unreadable/unwanted files & folders)
        var seenExcludes = Set<String>()
        for rawPattern in config.excludePatterns {
            let trimmed = rawPattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seenExcludes.insert(trimmed).inserted else { continue }
            args.append("--exclude=\(trimmed)")
        }

        // Defensive filter in case extraArguments are ever supplied
        let safeExtras = sanitizeArguments(extraArguments)
        args.append(contentsOf: safeExtras)

        // Configure SSH transport (always include BatchMode=yes so auth failures report clearly instead of hanging)
        if config.targetType == .ssh {
            let port = config.sshPort
            let identity = NSString(string: config.sshIdentityFile.trimmingCharacters(in: .whitespacesAndNewlines))
                .expandingTildeInPath
            var sshParts: [String] = ["ssh", "-o", "BatchMode=yes"]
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
            args.append("-e")
            args.append(sshParts.joined(separator: " "))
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

    /// Escapes the remote path component of an rsync SSH destination (`user@host:/path with spaces/`)
    /// so the remote shell invoked by macOS `openrsync` (which lacks `--protect-args`) does not split
    /// paths containing spaces or shell metacharacters.
    public static func escapeRemoteSSHDestination(_ raw: String) -> String {
        let hostPrefix: String
        let pathPart: String

        if let bracketColon = raw.range(of: "]:") {
            hostPrefix = String(raw[..<bracketColon.upperBound]) // includes `]:`
            pathPart = String(raw[bracketColon.upperBound...])
        } else if let colonIdx = raw.firstIndex(of: ":") {
            let afterColon = raw.index(after: colonIdx)
            hostPrefix = String(raw[..<afterColon]) // includes `:`
            pathPart = String(raw[afterColon...])
        } else {
            return raw
        }

        guard !pathPart.isEmpty else { return raw }

        // If already wrapped in matching single or double quotes, keep as-is
        if (pathPart.hasPrefix("'") && pathPart.hasSuffix("'") && pathPart.count >= 2) ||
           (pathPart.hasPrefix("\"") && pathPart.hasSuffix("\"") && pathPart.count >= 2) {
            return raw
        }

        // Only quote when the remote path contains spaces or shell-sensitive characters
        let shellSensitive = CharacterSet(charactersIn: " \t()[]{}&;|$`*?<>!#'\"")
        guard pathPart.rangeOfCharacter(from: shellSensitive) != nil else {
            return raw
        }

        // Normalize manual `\ ` escapes before single-quoting so backslashes don't become literal inside quotes
        let unescaped = pathPart.replacingOccurrences(of: "\\ ", with: " ")

        // Preserve leading `~/` tilde expansion outside single quotes if present
        if unescaped.hasPrefix("~/") {
            let remainder = String(unescaped.dropFirst(2))
            let quoted = "'" + remainder.replacingOccurrences(of: "'", with: "'\\''") + "'"
            return "\(hostPrefix)~/\(quoted)"
        }

        let quoted = "'" + unescaped.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "\(hostPrefix)\(quoted)"
    }

    /// Converts an absolute or tilde-prefixed path into a clean rsync `--exclude` pattern anchored
    /// to `sourcePath` when inside the source folder (e.g. `/Users/me/Library/Mail` with source `~`
    /// becomes `/Library/Mail`).
    public static func relativeExcludePattern(forPath path: String, sourcePath: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let expandedTarget = NSString(string: trimmed).expandingTildeInPath
        var normalizedSource = NSString(string: sourcePath.trimmingCharacters(in: .whitespacesAndNewlines))
            .expandingTildeInPath
        while normalizedSource.count > 1 && normalizedSource.hasSuffix("/") {
            normalizedSource.removeLast()
        }

        if !normalizedSource.isEmpty && expandedTarget.hasPrefix(normalizedSource + "/") {
            let rel = String(expandedTarget.dropFirst(normalizedSource.count))
            return rel.hasPrefix("/") ? rel : "/\(rel)"
        }

        return trimmed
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
