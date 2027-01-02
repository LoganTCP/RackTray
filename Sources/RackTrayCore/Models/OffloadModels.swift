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

public enum BackupScheduleFrequency: String, Codable, Sendable, CaseIterable, Identifiable {
    case disabled
    case hourly
    case daily
    case weekly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .disabled: return "Off"
        case .hourly: return "Hourly"
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        }
    }
}

public enum BackupDueReason: Sendable, Equatable {
    case scheduledWindow
    case missedCatchUp(missedSlot: Date)
}

public enum OffloadTransferMode: String, Sendable, Equatable {
    case oneWayBackup
    case serverCleanup
}

public struct BackupScheduleConfig: Codable, Sendable, Equatable {
    public var frequency: BackupScheduleFrequency
    /// 0...23 (used for daily & weekly)
    public var hour: Int
    /// 0...59 (used for hourly, daily & weekly)
    public var minute: Int
    /// 1 = Sunday ... 7 = Saturday (used for weekly)
    public var weekday: Int
    public var lastScheduledRunAt: Date?
    /// When true, catches up on a missed scheduled backup after Mac wake or next app launch.
    public var runMissedOnWakeOrLaunch: Bool
    /// Timestamp when the current schedule / catch-up baseline was armed so enabling a schedule
    /// does not immediately trigger a past slot from before it was enabled.
    public var scheduleEnabledAt: Date?

    public init(
        frequency: BackupScheduleFrequency = .disabled,
        hour: Int = 2,
        minute: Int = 0,
        weekday: Int = 1,
        lastScheduledRunAt: Date? = nil,
        runMissedOnWakeOrLaunch: Bool = false,
        scheduleEnabledAt: Date? = nil
    ) {
        self.frequency = frequency
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
        self.weekday = min(max(weekday, 1), 7)
        self.lastScheduledRunAt = lastScheduledRunAt
        self.runMissedOnWakeOrLaunch = runMissedOnWakeOrLaunch
        self.scheduleEnabledAt = scheduleEnabledAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.frequency = (try? c.decodeIfPresent(BackupScheduleFrequency.self, forKey: .frequency)) ?? .disabled
        let rawHour = (try? c.decodeIfPresent(Int.self, forKey: .hour)) ?? 2
        let rawMinute = (try? c.decodeIfPresent(Int.self, forKey: .minute)) ?? 0
        let rawWeekday = (try? c.decodeIfPresent(Int.self, forKey: .weekday)) ?? 1
        self.hour = min(max(rawHour, 0), 23)
        self.minute = min(max(rawMinute, 0), 59)
        self.weekday = min(max(rawWeekday, 1), 7)
        self.lastScheduledRunAt = try? c.decodeIfPresent(Date.self, forKey: .lastScheduledRunAt)
        self.runMissedOnWakeOrLaunch = (try? c.decodeIfPresent(Bool.self, forKey: .runMissedOnWakeOrLaunch)) ?? false
        self.scheduleEnabledAt = try? c.decodeIfPresent(Date.self, forKey: .scheduleEnabledAt)
    }

    public var isEnabled: Bool {
        frequency != .disabled
    }

    public static let weekdayNames: [(value: Int, short: String, full: String)] = [
        (1, "Sun", "Sunday"),
        (2, "Mon", "Monday"),
        (3, "Tue", "Tuesday"),
        (4, "Wed", "Wednesday"),
        (5, "Thu", "Thursday"),
        (6, "Fri", "Friday"),
        (7, "Sat", "Saturday")
    ]

    public var summaryText: String {
        let timeStr = formattedTime
        switch frequency {
        case .disabled:
            return "Manual only"
        case .hourly:
            return String(format: "Hourly at :%02d", minute)
        case .daily:
            return "Daily at \(timeStr)"
        case .weekly:
            let day = Self.weekdayNames.first(where: { $0.value == weekday })?.short ?? "Sun"
            return "Weekly · \(day) \(timeStr)"
        }
    }

    private var formattedTime: String {
        let period = hour >= 12 ? "PM" : "AM"
        let displayHour = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d %@", displayHour, minute, period)
    }

    /// Returns the most recent scheduled trigger time at or before `now`.
    public func mostRecentScheduledDate(atOrBefore now: Date, calendar: Calendar = .current) -> Date? {
        guard frequency != .disabled else { return nil }
        var comps = DateComponents()
        comps.second = 0
        switch frequency {
        case .disabled:
            return nil
        case .hourly:
            comps.minute = minute
        case .daily:
            comps.hour = hour
            comps.minute = minute
        case .weekly:
            comps.weekday = weekday
            comps.hour = hour
            comps.minute = minute
        }
        // Check if `now` itself matches down to the minute, otherwise search backward
        let nowMinute = calendar.date(bySetting: .second, value: 0, of: now) ?? now
        if calendar.date(nowMinute, matchesComponents: comps) {
            return nowMinute
        }
        return calendar.nextDate(
            after: now,
            matching: comps,
            matchingPolicy: .nextTimePreservingSmallerComponents,
            repeatedTimePolicy: .first,
            direction: .backward
        )
    }

    /// Returns the next upcoming scheduled trigger time strictly after `now`.
    public func nextRunDate(after now: Date, calendar: Calendar = .current) -> Date? {
        guard frequency != .disabled else { return nil }
        var comps = DateComponents()
        comps.second = 0
        switch frequency {
        case .disabled:
            return nil
        case .hourly:
            comps.minute = minute
        case .daily:
            comps.hour = hour
            comps.minute = minute
        case .weekly:
            comps.weekday = weekday
            comps.hour = hour
            comps.minute = minute
        }
        return calendar.nextDate(
            after: now,
            matching: comps,
            matchingPolicy: .nextTimePreservingSmallerComponents,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }

    /// Evaluates whether a scheduled backup should run right now, distinguishing between
    /// an on-time 5-minute trigger window and an opted-in missed-schedule catch-up run.
    public func dueReason(now: Date = Date(), calendar: Calendar = .current) -> BackupDueReason? {
        guard let slot = mostRecentScheduledDate(atOrBefore: now, calendar: calendar) else {
            return nil
        }
        if let lastRun = lastScheduledRunAt, lastRun >= slot {
            return nil
        }
        let elapsed = now.timeIntervalSince(slot)
        // Fire within a 5-minute grace window of the scheduled slot so waking/polling doesn't miss it.
        if elapsed >= 0 && elapsed < 300 {
            return .scheduledWindow
        }

        guard runMissedOnWakeOrLaunch, elapsed >= 300 else {
            return nil
        }
        // Only catch up on slots that occurred after the schedule was armed (or after a previous run).
        if let armedAt = scheduleEnabledAt, slot < armedAt {
            return nil
        }
        guard lastScheduledRunAt != nil || scheduleEnabledAt != nil else {
            return nil
        }
        return .missedCatchUp(missedSlot: slot)
    }

    /// Returns true if the current scheduled window (`mostRecentScheduledDate`) is due now
    /// (either within the 5-minute window or as an opted-in missed catch-up run).
    public func isDue(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        dueReason(now: now, calendar: calendar) != nil
    }
}

public struct OffloadConfig: Codable, Sendable, Equatable {
    public var sourcePath: String
    public var targetType: OffloadTargetType
    /// For SSH: e.g. "user@192.168.1.x:/mnt/backups/"
    /// For SMB: e.g. "/Volumes/Backups/Folder/"
    public var destinationTarget: String
    public var sshPort: Int
    public var sshIdentityFile: String
    public var rsyncBinaryPath: String
    public var preserveTrailingSlash: Bool
    /// Optional for SSH mode: allows mounting & opening a companion SMB share in Finder.
    public var sshMountSMBEnabled: Bool
    public var sshSMBShareURL: String
    /// Recurring automatic backup schedule (disabled by default).
    public var schedule: BackupScheduleConfig
    /// Optional rsync `--exclude=<pattern>` rules (e.g., `/Library/Caches/`, `*.tmp`, `.DS_Store`).
    public var excludePatterns: [String]

    /// Common macOS home-directory paths (TCC-protected databases, caches, trash) that typically
    /// trigger `Operation not permitted` or transient errors when backing up `~`.
    public static let macOSHomeDefaultExcludes: [String] = [
        "/Library/Caches/",
        "/Library/Application Support/CallHistoryTransactions/",
        "/Library/Application Support/CallHistoryDB/",
        "/Library/Application Support/MobileSync/",
        "/Library/Application Support/FileProvider/",
        "/Library/CloudStorage/",
        "/Library/Mail/",
        "/Library/Messages/",
        "/Library/Safari/",
        "/Library/HomeKit/",
        "/Library/Suggestions/",
        "/Library/PersonalizationPortrait/",
        "/Library/Metadata/",
        "/Library/Cookies/",
        "/Library/Accounts/",
        "/Library/IdentityServices/",
        "/Library/CoreFollowUp/",
        "/.Trash/",
        ".DS_Store"
    ]

    public init(
        sourcePath: String = "",
        targetType: OffloadTargetType = .ssh,
        destinationTarget: String = "",
        sshPort: Int = 22,
        sshIdentityFile: String = "",
        rsyncBinaryPath: String = "/usr/bin/rsync",
        preserveTrailingSlash: Bool = true,
        sshMountSMBEnabled: Bool = false,
        sshSMBShareURL: String = "",
        schedule: BackupScheduleConfig = BackupScheduleConfig(),
        excludePatterns: [String] = []
    ) {
        self.sourcePath = sourcePath
        self.targetType = targetType
        self.destinationTarget = destinationTarget
        self.sshPort = sshPort
        self.sshIdentityFile = sshIdentityFile
        self.rsyncBinaryPath = rsyncBinaryPath
        self.preserveTrailingSlash = preserveTrailingSlash
        self.sshMountSMBEnabled = sshMountSMBEnabled
        self.sshSMBShareURL = sshSMBShareURL
        self.schedule = schedule
        self.excludePatterns = excludePatterns
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sourcePath = (try? c.decodeIfPresent(String.self, forKey: .sourcePath)) ?? ""
        self.targetType = (try? c.decodeIfPresent(OffloadTargetType.self, forKey: .targetType)) ?? .ssh
        self.destinationTarget = (try? c.decodeIfPresent(String.self, forKey: .destinationTarget)) ?? ""
        self.sshPort = (try? c.decodeIfPresent(Int.self, forKey: .sshPort)) ?? 22
        self.sshIdentityFile = (try? c.decodeIfPresent(String.self, forKey: .sshIdentityFile)) ?? ""
        self.rsyncBinaryPath = (try? c.decodeIfPresent(String.self, forKey: .rsyncBinaryPath)) ?? "/usr/bin/rsync"
        self.preserveTrailingSlash = (try? c.decodeIfPresent(Bool.self, forKey: .preserveTrailingSlash)) ?? true
        self.sshMountSMBEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .sshMountSMBEnabled)) ?? false
        self.sshSMBShareURL = (try? c.decodeIfPresent(String.self, forKey: .sshSMBShareURL)) ?? ""
        self.schedule = (try? c.decodeIfPresent(BackupScheduleConfig.self, forKey: .schedule)) ?? BackupScheduleConfig()
        self.excludePatterns = (try? c.decodeIfPresent([String].self, forKey: .excludePatterns)) ?? []
    }

    public var isConfigured: Bool {
        !sourcePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !destinationTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var resolvedSSHSMBURL: URL? {
        guard targetType == .ssh, sshMountSMBEnabled else { return nil }
        let trimmed = sshSMBShareURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "smb://\(trimmed)"
        if let direct = URL(string: normalized) {
            return direct
        }
        // Percent-encode spaces and non-ASCII characters in share paths (e.g. "smb://192.168.1.5/Backups/MacBook Air 2022")
        let decoded = normalized.removingPercentEncoding ?? normalized
        if let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
           let url = URL(string: encoded) {
            return url
        }
        return nil
    }
}

public struct RsyncProgress: Sendable, Equatable {
    public var currentFile: String?
    public var filePercent: Double?
    public var totalPercent: Double?
    public var checkedItemsCount: Int
    public var totalItemsCount: Int?
    public var transferredBytesText: String?
    public var transferRate: String?
    public var eta: String?
    public var filesTransferredCount: Int
    public var deletedItemsCount: Int
    public var recentLines: [String]

    public init(
        currentFile: String? = nil,
        filePercent: Double? = nil,
        totalPercent: Double? = nil,
        checkedItemsCount: Int = 0,
        totalItemsCount: Int? = nil,
        transferredBytesText: String? = nil,
        transferRate: String? = nil,
        eta: String? = nil,
        filesTransferredCount: Int = 0,
        deletedItemsCount: Int = 0,
        recentLines: [String] = []
    ) {
        self.currentFile = currentFile
        self.filePercent = filePercent
        self.totalPercent = totalPercent
        self.checkedItemsCount = checkedItemsCount
        self.totalItemsCount = totalItemsCount
        self.transferredBytesText = transferredBytesText
        self.transferRate = transferRate
        self.eta = eta
        self.filesTransferredCount = filesTransferredCount
        self.deletedItemsCount = deletedItemsCount
        self.recentLines = recentLines
    }
}

public struct RsyncSkippedItem: Sendable, Equatable, Identifiable {
    public var id: String { pattern }
    /// Normalized rsync `--exclude` pattern (relative to source root when possible, e.g. `/Library/Mail`).
    public let pattern: String
    /// Original path reported by `rsync`.
    public let rawPath: String
    /// Short error reason reported by `rsync` (e.g. `Operation not permitted`, `Permission denied`).
    public let reason: String

    public init(pattern: String, rawPath: String, reason: String) {
        self.pattern = pattern
        self.rawPath = rawPath
        self.reason = reason
    }
}

public enum OffloadRunState: Sendable, Equatable {
    case idle
    case running(RsyncProgress)
    case succeeded(summary: String, completedAt: Date, filesCount: Int, skippedItems: [RsyncSkippedItem] = [])
    case cancelled(at: Date)
    case failed(message: String, at: Date, troubleItems: [RsyncSkippedItem] = [], errorLog: [String] = [])

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

/// Independent folder backup profile (v1.7.0 multiple folder backup profiles).
public struct BackupProfileConfig: Codable, Sendable, Equatable, Identifiable {
    /// Deterministic UUID used when migrating a single v1.6.x `offload` config into `backupProfiles`.
    public static let legacyMigratedID = UUID(uuidString: "C3000000-0000-4000-8000-000000000001")!

    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var config: OffloadConfig
    public var notifyOnCompletion: Bool
    public var notifyOnMissedCatchUp: Bool

    public init(
        id: UUID = UUID(),
        name: String = "Primary Backup",
        enabled: Bool = true,
        config: OffloadConfig = OffloadConfig(),
        notifyOnCompletion: Bool = true,
        notifyOnMissedCatchUp: Bool = true
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.config = config
        self.notifyOnCompletion = notifyOnCompletion
        self.notifyOnMissedCatchUp = notifyOnMissedCatchUp
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Backup Profile"
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        self.config = (try? c.decodeIfPresent(OffloadConfig.self, forKey: .config)) ?? OffloadConfig()
        self.notifyOnCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnCompletion)) ?? true
        self.notifyOnMissedCatchUp = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnMissedCatchUp)) ?? true
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let src = config.sourcePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !src.isEmpty {
            let last = URL(fileURLWithPath: NSString(string: src).expandingTildeInPath).lastPathComponent
            if !last.isEmpty && last != "/" { return last }
        }
        return "Folder Backup"
    }

    public var isConfigured: Bool {
        enabled && config.isConfigured
    }
}
