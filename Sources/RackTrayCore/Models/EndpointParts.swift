import Foundation

public enum URLSchemeOption: String, Codable, Sendable, CaseIterable, Identifiable {
    case http
    case https

    public var id: String { rawValue }
    public var displayName: String { rawValue.uppercased() }
}

/// Structured representation of a server URL split into Scheme, Host/IP, Port, and optional Path+Query.
/// Allows forms to pre-fill real plain-text defaults for scheme, port, and path while leaving only Host/IP empty.
public struct EndpointURLParts: Sendable, Equatable {
    public var scheme: URLSchemeOption
    public var host: String
    public var port: String
    public var path: String

    public init(scheme: URLSchemeOption, host: String, port: String, path: String = "") {
        self.scheme = scheme
        self.host = host
        self.port = port
        self.path = path
    }

    public static func parse(
        _ raw: String,
        defaultScheme: URLSchemeOption,
        defaultPort: String,
        defaultPath: String = ""
    ) -> EndpointURLParts {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return EndpointURLParts(
                scheme: defaultScheme,
                host: "",
                port: defaultPort,
                path: defaultPath
            )
        }

        let withScheme = trimmed.contains("://") ? trimmed : "\(defaultScheme.rawValue)://\(trimmed)"
        guard let components = URLComponents(string: withScheme) else {
            return EndpointURLParts(
                scheme: defaultScheme,
                host: trimmed,
                port: defaultPort,
                path: defaultPath
            )
        }

        let parsedScheme: URLSchemeOption = (components.scheme?.lowercased() == "http") ? .http : .https
        var parsedHost = components.host ?? ""
        // URLComponents strips brackets from IPv6 hosts in some SDK versions; keep clean bare host in field
        if parsedHost.hasPrefix("[") && parsedHost.hasSuffix("]") {
            parsedHost = String(parsedHost.dropFirst().dropLast())
        }

        let parsedPort = components.port.map(String.init) ?? ""
        var parsedPath = components.percentEncodedPath
        if let query = components.percentEncodedQuery, !query.isEmpty {
            parsedPath += "?\(query)"
        }
        if parsedPath == "/" && defaultPath.isEmpty {
            parsedPath = ""
        }

        return EndpointURLParts(
            scheme: parsedScheme,
            host: parsedHost,
            port: parsedPort,
            path: parsedPath
        )
    }

    /// Composes the full URL string. Returns empty string if `host` is empty so unconfigured checks stay accurate.
    public func composedURLString(includePath: Bool = true) -> String {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else { return "" }

        // Automatically bracket raw IPv6 addresses (e.g. fd7a:115c::1 -> [fd7a:115c::1])
        let formattedHost: String
        if cleanHost.contains(":") && !(cleanHost.hasPrefix("[") && cleanHost.hasSuffix("]")) {
            formattedHost = "[\(cleanHost)]"
        } else {
            formattedHost = cleanHost
        }

        let cleanPort = port.trimmingCharacters(in: .whitespacesAndNewlines)
        let portSegment = cleanPort.isEmpty ? "" : ":\(cleanPort)"

        var pathSegment = ""
        if includePath {
            let cleanPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanPath.isEmpty {
                pathSegment = cleanPath.hasPrefix("/") ? cleanPath : "/\(cleanPath)"
            }
        }

        return "\(scheme.rawValue)://\(formattedHost)\(portSegment)\(pathSegment)"
    }
}

/// Structured representation of an SSH login (`user@host`) with a real default username and blank IP/host field.
public struct SSHTargetParts: Sendable, Equatable {
    public var user: String
    public var host: String

    public init(user: String, host: String) {
        self.user = user
        self.host = host
    }

    public static func parse(_ raw: String, defaultUser: String = "root") -> SSHTargetParts {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SSHTargetParts(user: defaultUser, host: "")
        }

        if let atIndex = trimmed.lastIndex(of: "@") {
            let userPart = String(trimmed[..<atIndex])
            let hostPart = String(trimmed[trimmed.index(after: atIndex)...])
            return SSHTargetParts(user: userPart, host: hostPart)
        } else {
            return SSHTargetParts(user: "", host: trimmed)
        }
    }

    /// Composes `user@host`. Returns empty string if `host` is empty.
    public func composedTarget() -> String {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else { return "" }
        let cleanUser = user.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleanUser.isEmpty ? cleanHost : "\(cleanUser)@\(cleanHost)"
    }
}

/// Structured representation of an rsync SSH destination (`user@host:/remote/path/`).
public struct SSHBackupTargetParts: Sendable, Equatable {
    public var user: String
    public var host: String
    public var remotePath: String

    public init(user: String, host: String, remotePath: String) {
        self.user = user
        self.host = host
        self.remotePath = remotePath
    }

    public static func parse(
        _ raw: String,
        defaultUser: String = "root",
        defaultRemotePath: String = "/mnt/backups/"
    ) -> SSHBackupTargetParts {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SSHBackupTargetParts(user: defaultUser, host: "", remotePath: defaultRemotePath)
        }

        // Ignore local SMB paths like "/Volumes/..." if user toggled targetType from SMB -> SSH
        if trimmed.hasPrefix("/") {
            return SSHBackupTargetParts(user: defaultUser, host: "", remotePath: defaultRemotePath)
        }

        var userHostPart = trimmed
        var pathPart = defaultRemotePath

        if let bracketColon = trimmed.range(of: "]:") {
            userHostPart = String(trimmed[..<bracketColon.lowerBound]) + "]"
            pathPart = String(trimmed[bracketColon.upperBound...])
        } else if let colonIdx = trimmed.firstIndex(of: ":") {
            userHostPart = String(trimmed[..<colonIdx])
            pathPart = String(trimmed[trimmed.index(after: colonIdx)...])
        }

        let ssh = SSHTargetParts.parse(userHostPart, defaultUser: defaultUser)
        var cleanHost = ssh.host
        if cleanHost.hasPrefix("[") && cleanHost.hasSuffix("]") {
            cleanHost = String(cleanHost.dropFirst().dropLast())
        }
        return SSHBackupTargetParts(user: ssh.user, host: cleanHost, remotePath: pathPart)
    }

    /// Composes `user@host:/remote/path/`. Returns empty string if `host` is empty.
    public func composedTarget() -> String {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else { return "" }

        let formattedHost: String
        if cleanHost.contains(":") && !(cleanHost.hasPrefix("[") && cleanHost.hasSuffix("]")) {
            formattedHost = "[\(cleanHost)]"
        } else {
            formattedHost = cleanHost
        }

        let cleanUser = user.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = cleanUser.isEmpty ? formattedHost : "\(cleanUser)@\(formattedHost)"
        let cleanPath = remotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(prefix):\(cleanPath)"
    }
}
