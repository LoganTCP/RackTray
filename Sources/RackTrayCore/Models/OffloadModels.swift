import Foundation

public enum OffloadTargetType: String, Codable, Sendable, CaseIterable, Identifiable {
    case ssh
    case smb

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ssh: return "SSH"
        case .smb: return "Mounted SMB"
        }
    }
}

public struct OffloadConfig: Codable, Sendable, Equatable {
    public var sourcePath: String
    public var targetType: OffloadTargetType
    /// For SSH: e.g. "user@192.168.1.20:/mnt/tank/music/"
    /// For SMB: e.g. "/Volumes/Media/Music/"
    public var destinationTarget: String
    public var sshPort: Int
    public var sshIdentityFile: String
    public var rsyncBinaryPath: String
    public var preserveTrailingSlash: Bool

    public init(
        sourcePath: String = "",
        targetType: OffloadTargetType = .ssh,
        destinationTarget: String = "",
        sshPort: Int = 22,
        sshIdentityFile: String = "",
        rsyncBinaryPath: String = "/usr/bin/rsync",
        preserveTrailingSlash: Bool = true
    ) {
        self.sourcePath = sourcePath
        self.targetType = targetType
        self.destinationTarget = destinationTarget
        self.sshPort = sshPort
        self.sshIdentityFile = sshIdentityFile
        self.rsyncBinaryPath = rsyncBinaryPath
        self.preserveTrailingSlash = preserveTrailingSlash
    }

    public var isConfigured: Bool {
        !sourcePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct RsyncProgress: Sendable, Equatable {
    public var currentFile: String?
    public var filePercent: Double?
    public var transferredBytesText: String?
    public var transferRate: String?
    public var eta: String?
    public var filesTransferredCount: Int
    public var recentLines: [String]

    public init(
        currentFile: String? = nil,
        filePercent: Double? = nil,
        transferredBytesText: String? = nil,
        transferRate: String? = nil,
        eta: String? = nil,
        filesTransferredCount: Int = 0,
        recentLines: [String] = []
    ) {
        self.currentFile = currentFile
        self.filePercent = filePercent
        self.transferredBytesText = transferredBytesText
        self.transferRate = transferRate
        self.eta = eta
        self.filesTransferredCount = filesTransferredCount
        self.recentLines = recentLines
    }
}

public enum OffloadRunState: Sendable, Equatable {
    case idle
    case running(RsyncProgress)
    case succeeded(summary: String, completedAt: Date, filesCount: Int)
    case cancelled(at: Date)
    case failed(message: String, at: Date)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}
