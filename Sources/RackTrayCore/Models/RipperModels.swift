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
        self.notifyOnCompletion = notifyOnCompletion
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

public enum RipStage: String, Codable, Sendable, Equatable {
    case idle
    case identifying
    case ripping
    case transcoding
    case waiting
    case completed
    case failed

    public var displayLabel: String {
        switch self {
        case .idle: return "Idle"
        case .identifying: return "Identifying"
        case .ripping: return "Ripping"
        case .transcoding: return "Transcoding"
        case .waiting: return "Queued"
        case .completed: return "Completed"
        case .failed: return "Failed"
        }
    }

    public var isActive: Bool {
        switch self {
        case .identifying, .ripping, .transcoding, .waiting:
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
