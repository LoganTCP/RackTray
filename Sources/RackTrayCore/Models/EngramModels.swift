import Foundation

public enum EngramSourceMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case httpEndpoint = "http"
    case sshDocker = "ssh_docker"
    case logFile = "log"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .httpEndpoint: return "HTTP Endpoint"
        case .sshDocker: return "SSH / Docker"
        case .logFile: return "Log File"
        }
    }
}

/// Configuration for a single Engram (`Jsakkos/engram`) disc ripping & episode matching instance.
public struct EngramInstanceConfig: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var mode: EngramSourceMode

    // HTTP Endpoint mode (default port 8000, uses `/api/jobs` + `/api/jobs/{id}/titles`)
    public var endpointURL: String
    public var allowSelfSignedCerts: Bool

    // Local / Mounted Log File mode (`~/.engram/engram.log`)
    public var logPath: String

    // SSH / Docker mode (`docker logs --tail 500 <container>` or remote `engram.log`)
    public var sshTarget: String
    public var sshPort: Int
    public var sshIdentityFile: String
    public var dockerContainerName: String
    public var remoteLogPath: String

    /// Optional explicit Engram Web GUI URL. When blank, defaults to endpoint base or `http://<ssh-host>:8000`.
    public var webGUIURL: String

    public var notifyOnCompletion: Bool
    public var notifyOnReviewNeeded: Bool

    public init(
        id: UUID = UUID(),
        name: String = "Engram",
        enabled: Bool = true,
        mode: EngramSourceMode = .httpEndpoint,
        endpointURL: String = "",
        allowSelfSignedCerts: Bool = false,
        logPath: String = "",
        sshTarget: String = "",
        sshPort: Int = 22,
        sshIdentityFile: String = "",
        dockerContainerName: String = "engram",
        remoteLogPath: String = "",
        webGUIURL: String = "",
        notifyOnCompletion: Bool = true,
        notifyOnReviewNeeded: Bool = true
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
        self.notifyOnReviewNeeded = notifyOnReviewNeeded
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Engram"
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        self.mode = (try? c.decodeIfPresent(EngramSourceMode.self, forKey: .mode)) ?? .httpEndpoint
        self.endpointURL = (try? c.decodeIfPresent(String.self, forKey: .endpointURL)) ?? ""
        self.allowSelfSignedCerts = (try? c.decodeIfPresent(Bool.self, forKey: .allowSelfSignedCerts)) ?? false
        self.logPath = (try? c.decodeIfPresent(String.self, forKey: .logPath)) ?? ""
        self.sshTarget = (try? c.decodeIfPresent(String.self, forKey: .sshTarget)) ?? ""
        self.sshPort = (try? c.decodeIfPresent(Int.self, forKey: .sshPort)) ?? 22
        self.sshIdentityFile = (try? c.decodeIfPresent(String.self, forKey: .sshIdentityFile)) ?? ""
        self.dockerContainerName = (try? c.decodeIfPresent(String.self, forKey: .dockerContainerName)) ?? "engram"
        self.remoteLogPath = (try? c.decodeIfPresent(String.self, forKey: .remoteLogPath)) ?? ""
        self.webGUIURL = (try? c.decodeIfPresent(String.self, forKey: .webGUIURL)) ?? ""
        self.notifyOnCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnCompletion)) ?? true
        self.notifyOnReviewNeeded = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnReviewNeeded)) ?? true
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Engram" : trimmed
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

    /// Base HTTP URL of the Engram server (e.g. `http://engram-host:8000`).
    public var resolvedBaseURL: URL? {
        guard mode == .httpEndpoint else { return nil }
        let trimmed = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = EndpointURLParts.parse(trimmed, defaultScheme: .http, defaultPort: "8000", defaultPath: "")
        let base = parts.composedURLString(includePath: false)
        return base.isEmpty ? nil : URL(string: base)
    }

    /// Resolves the Engram Web GUI URL for one-click launch from the HUD.
    public var resolvedWebGUIURL: URL? {
        let explicit = webGUIURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !explicit.isEmpty {
            let normalized = explicit.contains("://") ? explicit : "http://\(explicit)"
            return URL(string: normalized)
        }
        switch mode {
        case .httpEndpoint:
            return resolvedBaseURL
        case .sshDocker:
            let ssh = SSHTargetParts.parse(sshTarget)
            let host = ssh.host.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty else { return nil }
            let formatted = (host.contains(":") && !(host.hasPrefix("[") && host.hasSuffix("]"))) ? "[\(host)]" : host
            return URL(string: "http://\(formatted):8000")
        case .logFile:
            return nil
        }
    }
}

public enum EngramContentType: String, Codable, Sendable, Equatable {
    case tv
    case movie
    case unknown

    public var displayBadge: String? {
        switch self {
        case .tv: return "TV"
        case .movie: return "MOVIE"
        case .unknown: return nil
        }
    }
}

public enum EngramJobStage: String, Codable, Sendable, Equatable {
    case idle
    case identifying
    case backingUp = "backing_up"
    case reviewNeeded = "review_needed"
    case ripping
    case matching
    case organizing
    case completed
    case failed

    public var displayLabel: String {
        switch self {
        case .idle: return "Idle"
        case .identifying: return "Identifying"
        case .backingUp: return "Backing Up"
        case .reviewNeeded: return "Review Needed"
        case .ripping: return "Ripping"
        case .matching: return "Matching"
        case .organizing: return "Organizing"
        case .completed: return "Completed"
        case .failed: return "Failed"
        }
    }

    /// Actively processing a disc right now.
    public var isActive: Bool {
        switch self {
        case .identifying, .backingUp, .ripping, .matching, .organizing:
            return true
        case .idle, .reviewNeeded, .completed, .failed:
            return false
        }
    }

    /// Waiting for Human-in-the-Loop input in Engram's Web GUI.
    public var needsAttention: Bool {
        self == .reviewNeeded
    }
}

public struct EngramTitleInfo: Sendable, Equatable {
    public let titleIndex: Int
    public let isSelected: Bool
    public let state: String
    public let matchedEpisode: String?
    public let outputFilename: String?
    public let isExtra: Bool

    public init(
        titleIndex: Int,
        isSelected: Bool = true,
        state: String = "pending",
        matchedEpisode: String? = nil,
        outputFilename: String? = nil,
        isExtra: Bool = false
    ) {
        self.titleIndex = titleIndex
        self.isSelected = isSelected
        self.state = state
        self.matchedEpisode = matchedEpisode
        self.outputFilename = outputFilename
        self.isExtra = isExtra
    }
}

public struct EngramJob: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let contentType: EngramContentType
    public let stage: EngramJobStage
    /// Progress 0...100 (nil if indeterminate)
    public let progressPercent: Double?
    /// Ripping speed string from Engram (e.g. `"2.3x"`)
    public let speed: String?
    /// Estimated seconds remaining
    public let etaSeconds: Int?
    /// 1-based or 0-based current title index reported by Engram
    public let currentTitle: Int?
    public let totalTitles: Int?
    /// Active or most recently matched TV episode code (e.g. `"S01E03"`)
    public let currentEpisode: String?
    /// Count of remaining selected episodes/titles yet to finish on this disc
    public let remainingEpisodesCount: Int?
    public let reviewReason: String?
    public let errorMessage: String?
    public let driveID: String?
    public let detailLine: String?
    public let updatedAt: Date

    public init(
        id: String,
        title: String,
        contentType: EngramContentType = .unknown,
        stage: EngramJobStage,
        progressPercent: Double? = nil,
        speed: String? = nil,
        etaSeconds: Int? = nil,
        currentTitle: Int? = nil,
        totalTitles: Int? = nil,
        currentEpisode: String? = nil,
        remainingEpisodesCount: Int? = nil,
        reviewReason: String? = nil,
        errorMessage: String? = nil,
        driveID: String? = nil,
        detailLine: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.contentType = contentType
        self.stage = stage
        self.progressPercent = progressPercent
        self.speed = speed
        self.etaSeconds = etaSeconds
        self.currentTitle = currentTitle
        self.totalTitles = totalTitles
        self.currentEpisode = currentEpisode
        self.remainingEpisodesCount = remainingEpisodesCount
        self.reviewReason = reviewReason
        self.errorMessage = errorMessage
        self.driveID = driveID
        self.detailLine = detailLine
        self.updatedAt = updatedAt
    }

    public var formattedETA: String? {
        guard let seconds = etaSeconds, seconds > 0 else { return nil }
        let hours = seconds / 3600
        let mins = (seconds % 3600) / 60
        let secs = seconds % 60
        if hours > 0 {
            return String(format: "%dh%02dm", hours, mins)
        } else if mins > 0 {
            return String(format: "%dm%02ds", mins, secs)
        } else {
            return "\(secs)s"
        }
    }
}

public struct EngramSnapshot: Sendable, Equatable {
    public let jobs: [EngramJob]
    public let sourceDescription: String
    public let checkedAt: Date

    public var activeJobs: [EngramJob] {
        jobs.filter { $0.stage.isActive }
    }

    public var reviewJobs: [EngramJob] {
        jobs.filter { $0.stage == .reviewNeeded }
    }

    public var primaryJob: EngramJob? {
        activeJobs.first ?? reviewJobs.first ?? jobs.first
    }

    public init(jobs: [EngramJob], sourceDescription: String, checkedAt: Date = Date()) {
        self.jobs = jobs
        self.sourceDescription = sourceDescription
        self.checkedAt = checkedAt
    }
}

public struct CompletedEngramEvent: Sendable, Equatable {
    public let jobID: String
    public let title: String
    public let contentType: EngramContentType
    public let completedAt: Date

    public init(jobID: String, title: String, contentType: EngramContentType, completedAt: Date = Date()) {
        self.jobID = jobID
        self.title = title
        self.contentType = contentType
        self.completedAt = completedAt
    }
}

public struct EngramReviewNeededEvent: Sendable, Equatable {
    public let jobID: String
    public let title: String
    public let reason: String?
    public let triggeredAt: Date

    public init(jobID: String, title: String, reason: String? = nil, triggeredAt: Date = Date()) {
        self.jobID = jobID
        self.title = title
        self.reason = reason
        self.triggeredAt = triggeredAt
    }
}
