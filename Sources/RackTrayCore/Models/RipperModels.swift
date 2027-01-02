import Foundation

public enum RipperSourceMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case httpEndpoint = "http"
    case logFile = "log"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .httpEndpoint: return "ARM Endpoint"
        case .logFile: return "Log File"
        }
    }
}

public enum HandBrakeSourceMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case sshDocker = "ssh_docker"
    case httpEndpoint = "http"
    case logFile = "log"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sshDocker: return "SSH / Docker"
        case .httpEndpoint: return "HTTP Endpoint"
        case .logFile: return "Log File"
        }
    }
}

public struct HandBrakeConfig: Codable, Sendable, Equatable {
    /// When false, HandBrake is assumed to run on the same host/pipeline as ARM.
    /// When true, RackTray polls a separate HandBrake server independently.
    public var enabled: Bool
    public var mode: HandBrakeSourceMode

    // HTTP Endpoint mode
    public var endpointURL: String
    public var allowSelfSignedCerts: Bool

    // Local / Mounted SMB Log File mode
    public var logPath: String

    // SSH / Docker Container mode (e.g. jlesage/handbrake on Proxmox)
    public var sshTarget: String
    public var sshPort: Int
    public var sshIdentityFile: String
    public var dockerContainerName: String
    /// Optional remote log file path on the SSH host. If blank, reads `docker logs --tail 200 <container>`.
    public var remoteLogPath: String
    /// Optional explicit HandBrake Web GUI URL (e.g. `http://192.168.1.x:5800`).
    /// When blank in SSH/Docker mode, defaults to `http://<ssh-host>:5800` (jlesage/handbrake standard port).
    public var webGUIURL: String

    public var notifyOnCompletion: Bool

    public init(
        enabled: Bool = false,
        mode: HandBrakeSourceMode = .sshDocker,
        endpointURL: String = "",
        allowSelfSignedCerts: Bool = false,
        logPath: String = "",
        sshTarget: String = "",
        sshPort: Int = 22,
        sshIdentityFile: String = "",
        dockerContainerName: String = "handbrake",
        remoteLogPath: String = "",
        webGUIURL: String = "",
        notifyOnCompletion: Bool = true
    ) {
        self.enabled = enabled
        self.mode = mode
        self.endpointURL = endpointURL
        self.allowSelfSignedCerts = allowSelfSignedCerts
        self.logPath = logPath
        self.sshTarget = sshTarget
        self.sshPort = sshPort
        self.sshIdentityFile = sshIdentityFile
        self.dockerContainerName = dockerContainerName
        self.remoteLogPath = remoteLogPath
        self.webGUIURL = webGUIURL
        self.notifyOnCompletion = notifyOnCompletion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        self.mode = (try? c.decodeIfPresent(HandBrakeSourceMode.self, forKey: .mode)) ?? .sshDocker
        self.endpointURL = (try? c.decodeIfPresent(String.self, forKey: .endpointURL)) ?? ""
        self.allowSelfSignedCerts = (try? c.decodeIfPresent(Bool.self, forKey: .allowSelfSignedCerts)) ?? false
        self.logPath = (try? c.decodeIfPresent(String.self, forKey: .logPath)) ?? ""
        self.sshTarget = (try? c.decodeIfPresent(String.self, forKey: .sshTarget)) ?? ""
        self.sshPort = (try? c.decodeIfPresent(Int.self, forKey: .sshPort)) ?? 22
        self.sshIdentityFile = (try? c.decodeIfPresent(String.self, forKey: .sshIdentityFile)) ?? ""
        self.dockerContainerName = (try? c.decodeIfPresent(String.self, forKey: .dockerContainerName)) ?? "handbrake"
        self.remoteLogPath = (try? c.decodeIfPresent(String.self, forKey: .remoteLogPath)) ?? ""
        self.webGUIURL = (try? c.decodeIfPresent(String.self, forKey: .webGUIURL)) ?? ""
        self.notifyOnCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnCompletion)) ?? true
    }

    /// Resolves the browser URL for HandBrake's Web GUI (explicit override, or auto-derived `http://<host>:5800` for SSH/Docker).
    public var resolvedWebGUIURL: URL? {
        let explicit = webGUIURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !explicit.isEmpty {
            let normalized = explicit.contains("://") ? explicit : "http://\(explicit)"
            return URL(string: normalized)
        }
        switch mode {
        case .sshDocker:
            let ssh = SSHTargetParts.parse(sshTarget)
            let host = ssh.host.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty else { return nil }
            let formatted = (host.contains(":") && !(host.hasPrefix("[") && host.hasSuffix("]"))) ? "[\(host)]" : host
            return URL(string: "http://\(formatted):5800")
        case .httpEndpoint:
            let parts = EndpointURLParts.parse(endpointURL, defaultScheme: .http, defaultPort: "5800", defaultPath: "")
            let base = parts.composedURLString(includePath: false)
            return base.isEmpty ? nil : URL(string: base)
        case .logFile:
            return nil
        }
    }

    public var isConfigured: Bool {
        guard enabled else { return false }
        switch mode {
        case .httpEndpoint:
            return !endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .logFile:
            return !logPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .sshDocker:
            let hasHost = !sshTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasSource = !dockerContainerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                !remoteLogPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return hasHost && hasSource
        }
    }
}

/// Configuration for a single ARM (Automatic Ripping Machine) instance (v1.7.0 multi-instance support).
public struct ARMInstanceConfig: Codable, Sendable, Equatable, Identifiable {
    /// Deterministic UUID used when migrating a single v1.6.x ARM configuration into `armInstances`.
    public static let legacyMigratedID = UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!

    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var mode: RipperSourceMode
    public var endpointURL: String
    public var logPath: String
    public var allowSelfSignedCerts: Bool
    /// Optional explicit ARM Web GUI override. When blank in HTTP mode, derived from `endpointURL`.
    public var webGUIURL: String
    public var notifyOnCompletion: Bool

    public init(
        id: UUID = UUID(),
        name: String = "ARM Ripper",
        enabled: Bool = true,
        mode: RipperSourceMode = .httpEndpoint,
        endpointURL: String = "",
        logPath: String = "",
        allowSelfSignedCerts: Bool = false,
        webGUIURL: String = "",
        notifyOnCompletion: Bool = true
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.mode = mode
        self.endpointURL = endpointURL
        self.logPath = logPath
        self.allowSelfSignedCerts = allowSelfSignedCerts
        self.webGUIURL = webGUIURL
        self.notifyOnCompletion = notifyOnCompletion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "ARM Ripper"
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        self.mode = (try? c.decodeIfPresent(RipperSourceMode.self, forKey: .mode)) ?? .httpEndpoint
        self.endpointURL = (try? c.decodeIfPresent(String.self, forKey: .endpointURL)) ?? ""
        self.logPath = (try? c.decodeIfPresent(String.self, forKey: .logPath)) ?? ""
        self.allowSelfSignedCerts = (try? c.decodeIfPresent(Bool.self, forKey: .allowSelfSignedCerts)) ?? false
        self.webGUIURL = (try? c.decodeIfPresent(String.self, forKey: .webGUIURL)) ?? ""
        self.notifyOnCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnCompletion)) ?? true
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "ARM Ripper" : trimmed
    }

    public var isConfigured: Bool {
        guard enabled else { return false }
        switch mode {
        case .httpEndpoint:
            return !endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .logFile:
            return !logPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public var resolvedWebGUIURL: URL? {
        let explicit = webGUIURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !explicit.isEmpty {
            let normalized = explicit.contains("://") ? explicit : "http://\(explicit)"
            return URL(string: normalized)
        }
        guard mode == .httpEndpoint else { return nil }
        let trimmed = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = EndpointURLParts.parse(trimmed, defaultScheme: .http, defaultPort: "8080", defaultPath: "")
        let base = parts.composedURLString(includePath: false)
        return base.isEmpty ? nil : URL(string: base)
    }
}

/// Configuration for a single HandBrake server / Docker container instance (v1.7.0 multi-instance support).
public struct HandBrakeInstanceConfig: Codable, Sendable, Equatable, Identifiable {
    /// Deterministic UUID used when migrating a single v1.6.x HandBrake configuration into `handBrakeInstances`.
    public static let legacyMigratedID = UUID(uuidString: "B2000000-0000-4000-8000-000000000001")!

    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var mode: HandBrakeSourceMode
    public var endpointURL: String
    public var allowSelfSignedCerts: Bool
    public var logPath: String
    public var sshTarget: String
    public var sshPort: Int
    public var sshIdentityFile: String
    public var dockerContainerName: String
    public var remoteLogPath: String
    public var webGUIURL: String
    public var notifyOnCompletion: Bool

    public init(
        id: UUID = UUID(),
        name: String = "HandBrake",
        enabled: Bool = true,
        mode: HandBrakeSourceMode = .sshDocker,
        endpointURL: String = "",
        allowSelfSignedCerts: Bool = false,
        logPath: String = "",
        sshTarget: String = "",
        sshPort: Int = 22,
        sshIdentityFile: String = "",
        dockerContainerName: String = "handbrake",
        remoteLogPath: String = "",
        webGUIURL: String = "",
        notifyOnCompletion: Bool = true
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.mode = mode
        self.endpointURL = endpointURL
        self.allowSelfSignedCerts = allowSelfSignedCerts
        self.logPath = logPath
        self.sshTarget = sshTarget
        self.sshPort = sshPort
        self.sshIdentityFile = sshIdentityFile
        self.dockerContainerName = dockerContainerName
        self.remoteLogPath = remoteLogPath
        self.webGUIURL = webGUIURL
        self.notifyOnCompletion = notifyOnCompletion
    }

    public init(from legacy: HandBrakeConfig, id: UUID = HandBrakeInstanceConfig.legacyMigratedID, name: String = "HandBrake") {
        self.id = id
        self.name = name
        self.enabled = legacy.enabled
        self.mode = legacy.mode
        self.endpointURL = legacy.endpointURL
        self.allowSelfSignedCerts = legacy.allowSelfSignedCerts
        self.logPath = legacy.logPath
        self.sshTarget = legacy.sshTarget
        self.sshPort = legacy.sshPort
        self.sshIdentityFile = legacy.sshIdentityFile
        self.dockerContainerName = legacy.dockerContainerName
        self.remoteLogPath = legacy.remoteLogPath
        self.webGUIURL = legacy.webGUIURL
        self.notifyOnCompletion = legacy.notifyOnCompletion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "HandBrake"
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        self.mode = (try? c.decodeIfPresent(HandBrakeSourceMode.self, forKey: .mode)) ?? .sshDocker
        self.endpointURL = (try? c.decodeIfPresent(String.self, forKey: .endpointURL)) ?? ""
        self.allowSelfSignedCerts = (try? c.decodeIfPresent(Bool.self, forKey: .allowSelfSignedCerts)) ?? false
        self.logPath = (try? c.decodeIfPresent(String.self, forKey: .logPath)) ?? ""
        self.sshTarget = (try? c.decodeIfPresent(String.self, forKey: .sshTarget)) ?? ""
        self.sshPort = (try? c.decodeIfPresent(Int.self, forKey: .sshPort)) ?? 22
        self.sshIdentityFile = (try? c.decodeIfPresent(String.self, forKey: .sshIdentityFile)) ?? ""
        self.dockerContainerName = (try? c.decodeIfPresent(String.self, forKey: .dockerContainerName)) ?? "handbrake"
        self.remoteLogPath = (try? c.decodeIfPresent(String.self, forKey: .remoteLogPath)) ?? ""
        self.webGUIURL = (try? c.decodeIfPresent(String.self, forKey: .webGUIURL)) ?? ""
        self.notifyOnCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnCompletion)) ?? true
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if mode == .sshDocker {
            let container = dockerContainerName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !container.isEmpty { return container }
        }
        return "HandBrake"
    }

    public var asHandBrakeConfig: HandBrakeConfig {
        HandBrakeConfig(
            enabled: enabled,
            mode: mode,
            endpointURL: endpointURL,
            allowSelfSignedCerts: allowSelfSignedCerts,
            logPath: logPath,
            sshTarget: sshTarget,
            sshPort: sshPort,
            sshIdentityFile: sshIdentityFile,
            dockerContainerName: dockerContainerName,
            remoteLogPath: remoteLogPath,
            webGUIURL: webGUIURL,
            notifyOnCompletion: notifyOnCompletion
        )
    }

    public var resolvedWebGUIURL: URL? {
        asHandBrakeConfig.resolvedWebGUIURL
    }

    public var isConfigured: Bool {
        asHandBrakeConfig.isConfigured
    }
}

public enum RipStage: String, Codable, Sendable, Equatable {
    case idle
    case identifying
    case ripping
    case encoding
    case tagging
    case transcoding
    case waiting
    case completed
    case failed

    public var displayLabel: String {
        switch self {
        case .idle: return "Idle"
        case .identifying: return "Identifying"
        case .ripping: return "Ripping"
        case .encoding: return "Encoding"
        case .tagging: return "Tagging"
        case .transcoding: return "Transcoding"
        case .waiting: return "Queued"
        case .completed: return "Completed"
        case .failed: return "Failed"
        }
    }

    public var isActive: Bool {
        switch self {
        case .identifying, .ripping, .encoding, .tagging, .transcoding, .waiting:
            return true
        case .idle, .completed, .failed:
            return false
        }
    }
}

public struct RipJob: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let discType: String?
    public let stage: RipStage
    /// Progress from 0.0 to 100.0 (nil if indeterminate)
    public let progressPercent: Double?
    public let fps: Double?
    public let eta: String?
    public let detailLine: String?
    public let logfile: String?
    public let updatedAt: Date

    public init(
        id: String,
        title: String,
        discType: String? = nil,
        stage: RipStage,
        progressPercent: Double? = nil,
        fps: Double? = nil,
        eta: String? = nil,
        detailLine: String? = nil,
        logfile: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.discType = discType
        self.stage = stage
        self.progressPercent = progressPercent
        self.fps = fps
        self.eta = eta
        self.detailLine = detailLine
        self.logfile = logfile
        self.updatedAt = updatedAt
    }
}

public struct RipperSnapshot: Sendable, Equatable {
    public let jobs: [RipJob]
    public let sourceDescription: String
    public let checkedAt: Date

    public var activeJobs: [RipJob] {
        jobs.filter { $0.stage.isActive }
    }

    public var primaryJob: RipJob? {
        activeJobs.first ?? jobs.first
    }

    public init(jobs: [RipJob], sourceDescription: String, checkedAt: Date = Date()) {
        self.jobs = jobs
        self.sourceDescription = sourceDescription
        self.checkedAt = checkedAt
    }
}

public struct CompletedRipEvent: Sendable, Equatable {
    public let jobID: String
    public let title: String
    public let discType: String?
    public let completedAt: Date

    public init(jobID: String, title: String, discType: String? = nil, completedAt: Date = Date()) {
        self.jobID = jobID
        self.title = title
        self.discType = discType
        self.completedAt = completedAt
    }
}
