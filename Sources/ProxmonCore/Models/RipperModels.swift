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
