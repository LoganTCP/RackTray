import Foundation

public enum RipperMonitorError: LocalizedError, Sendable {
    case notConfigured
    case invalidEndpointURL(String)
    case httpError(statusCode: Int)
    case logFileNotFound(String)
    case unreadableLogFile(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Disc ripper source is not configured."
        case .invalidEndpointURL(let raw):
            return "Invalid ARM endpoint URL: \(raw)"
        case .httpError(let status):
            return "ARM endpoint returned HTTP \(status)."
        case .logFileNotFound(let path):
            return "Log file not found at \(path)"
        case .unreadableLogFile(let reason):
            return "Could not read log file: \(reason)"
        }
    }
}

public struct RipperPollResult: Sendable, Equatable {
    public let snapshot: RipperSnapshot
    public let newlyCompleted: [CompletedRipEvent]

    public init(snapshot: RipperSnapshot, newlyCompleted: [CompletedRipEvent]) {
        self.snapshot = snapshot
        self.newlyCompleted = newlyCompleted
    }
}

public actor RipperMonitorService {
    /// Tracks active jobs per ARM instance so multiple instances detect completions independently.
    private var trackedActiveJobsByInstance: [UUID: [String: RipJob]] = [:]
    private var notifiedCompletedByInstance: [UUID: Set<String>] = [:]
    /// Keeps freshly completed jobs visible briefly (60s) before falling back to idle.
    private var completedExpiryByInstance: [UUID: [String: Date]] = [:]

    public init() {}

    public func resetTracking() {
        trackedActiveJobsByInstance.removeAll()
        notifiedCompletedByInstance.removeAll()
        completedExpiryByInstance.removeAll()
    }

    public func poll(instance: ARMInstanceConfig, apiKey: String) async throws -> RipperPollResult {
        try await poll(
            instanceID: instance.id,
            mode: instance.mode,
            endpointURL: instance.endpointURL,
            apiKey: apiKey,
            allowSelfSignedCerts: instance.allowSelfSignedCerts,
            logPath: instance.logPath
        )
    }

    public func poll(
        mode: RipperSourceMode,
        endpointURL: String,
        apiKey: String,
        allowSelfSignedCerts: Bool,
        logPath: String
    ) async throws -> RipperPollResult {
        try await poll(
            instanceID: ARMInstanceConfig.legacyMigratedID,
            mode: mode,
            endpointURL: endpointURL,
            apiKey: apiKey,
            allowSelfSignedCerts: allowSelfSignedCerts,
            logPath: logPath
        )
    }

    public func poll(
        instanceID: UUID,
        mode: RipperSourceMode,
        endpointURL: String,
        apiKey: String,
        allowSelfSignedCerts: Bool,
        logPath: String
    ) async throws -> RipperPollResult {
        let jobs: [RipJob]
        let sourceDescription: String

        switch mode {
        case .httpEndpoint:
            let trimmed = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw RipperMonitorError.notConfigured }
            guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
                throw RipperMonitorError.invalidEndpointURL(trimmed)
            }
            jobs = try await fetchARMJobs(url: url, apiKey: apiKey, allowSelfSigned: allowSelfSignedCerts)
            sourceDescription = url.host ?? trimmed

        case .logFile:
            let expanded = NSString(string: logPath.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
            guard !expanded.isEmpty else { throw RipperMonitorError.notConfigured }
            guard FileManager.default.fileExists(atPath: expanded) else {
                throw RipperMonitorError.logFileNotFound(expanded)
            }
            let tailText = try Self.readTail(ofFileAtPath: expanded, maxBytes: 65_536)
            jobs = RipperParser.parseLogContent(tailText, sourcePath: expanded)
            sourceDescription = URL(fileURLWithPath: expanded).lastPathComponent
        }

        let now = Date()
        let completed = evaluateCompletions(for: instanceID, from: jobs, now: now)
        let visibleJobs = filterDisplayJobs(for: instanceID, jobs: jobs, now: now)
        let snapshot = RipperSnapshot(jobs: visibleJobs, sourceDescription: sourceDescription, checkedAt: now)
        return RipperPollResult(snapshot: snapshot, newlyCompleted: completed)
    }

    public func testConnection(instance: ARMInstanceConfig, apiKey: String) async throws -> String {
        try await testConnection(
            instanceID: instance.id,
            mode: instance.mode,
            endpointURL: instance.endpointURL,
            apiKey: apiKey,
            allowSelfSignedCerts: instance.allowSelfSignedCerts,
            logPath: instance.logPath
        )
    }

    public func testConnection(
        mode: RipperSourceMode,
        endpointURL: String,
        apiKey: String,
        allowSelfSignedCerts: Bool,
        logPath: String
    ) async throws -> String {
        try await testConnection(
            instanceID: ARMInstanceConfig.legacyMigratedID,
            mode: mode,
            endpointURL: endpointURL,
            apiKey: apiKey,
            allowSelfSignedCerts: allowSelfSignedCerts,
            logPath: logPath
        )
    }

    private func testConnection(
        instanceID: UUID,
        mode: RipperSourceMode,
        endpointURL: String,
        apiKey: String,
        allowSelfSignedCerts: Bool,
        logPath: String
    ) async throws -> String {
        let start = ContinuousClock.now
        let result = try await poll(
            instanceID: instanceID,
            mode: mode,
            endpointURL: endpointURL,
            apiKey: apiKey,
            allowSelfSignedCerts: allowSelfSignedCerts,
            logPath: logPath
        )
        let elapsed = start.duration(to: .now)
        let ms = max(1, Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000))
        if let job = result.snapshot.primaryJob {
            return "Connected to \(result.snapshot.sourceDescription) (\(ms) ms) · \(job.stage.displayLabel): \(job.title)"
        }
        return "Connected to \(result.snapshot.sourceDescription) (\(ms) ms) · Idle (drive waiting)"
    }

    private func filterDisplayJobs(for instanceID: UUID, jobs: [RipJob], now: Date) -> [RipJob] {
        var expiryMap = completedExpiryByInstance[instanceID] ?? [:]
        expiryMap = expiryMap.filter { $0.value > now }
        completedExpiryByInstance[instanceID] = expiryMap

        return jobs.filter { job in
            if job.stage == .completed {
                if let expiry = expiryMap[job.id], expiry > now {
                    return true
                }
                return false
            }
            return true
        }
    }

    /// Evaluates state transitions against prior active jobs (single-instance overload for unit tests).
    public func evaluateCompletions(from currentJobs: [RipJob], now: Date = Date()) -> [CompletedRipEvent] {
        evaluateCompletions(for: ARMInstanceConfig.legacyMigratedID, from: currentJobs, now: now)
    }

    /// Evaluates state transitions against prior active jobs for a specific ARM instance.
    public func evaluateCompletions(for instanceID: UUID, from currentJobs: [RipJob], now: Date = Date()) -> [CompletedRipEvent] {
        var trackedActiveJobs = trackedActiveJobsByInstance[instanceID] ?? [:]
        var notifiedCompletedIDs = notifiedCompletedByInstance[instanceID] ?? []
        var completedDisplayExpiry = completedExpiryByInstance[instanceID] ?? [:]

        var events: [CompletedRipEvent] = []
        var nextActive: [String: RipJob] = [:]
        let currentByID = Dictionary(uniqueKeysWithValues: currentJobs.map { ($0.id, $0) })

        for job in currentJobs {
            if job.stage.isActive {
                nextActive[job.id] = job
                notifiedCompletedIDs.remove(job.id)
                completedDisplayExpiry.removeValue(forKey: job.id)
            } else if job.stage == .completed {
                let wasPreviouslyActive = trackedActiveJobs[job.id] != nil
                if wasPreviouslyActive && !notifiedCompletedIDs.contains(job.id) {
                    notifiedCompletedIDs.insert(job.id)
                    completedDisplayExpiry[job.id] = now.addingTimeInterval(60)
                    events.append(CompletedRipEvent(
                        jobID: job.id,
                        title: job.title,
                        discType: job.discType,
                        completedAt: now
                    ))
                }
            }
        }

        // In ARM's active joblist endpoint, completed jobs often vanish from the list once finished.
        for (oldID, previousJob) in trackedActiveJobs {
            if currentByID[oldID] == nil && !notifiedCompletedIDs.contains(oldID) {
                notifiedCompletedIDs.insert(oldID)
                events.append(CompletedRipEvent(
                    jobID: oldID,
                    title: previousJob.title,
                    discType: previousJob.discType,
                    completedAt: now
                ))
            }
        }

        trackedActiveJobs = nextActive
        trackedActiveJobsByInstance[instanceID] = trackedActiveJobs
        notifiedCompletedByInstance[instanceID] = notifiedCompletedIDs
        completedExpiryByInstance[instanceID] = completedDisplayExpiry
        return events
    }

    // MARK: - Private I/O

    private func fetchARMJobs(url: URL, apiKey: String, allowSelfSigned: Bool) async throws -> [RipJob] {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        let delegate = SelfSignedTLSDelegate(allowedHost: url.host, allowSelfSigned: allowSelfSigned)
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
            request.setValue(trimmedKey, forHTTPHeaderField: "X-API-Key")
        }

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw RipperMonitorError.httpError(statusCode: http.statusCode)
        }

        let parsed = try RipperParser.parseARMJSON(data)
        return await enrichAudioJobsWithABCDEProgress(parsed, baseURL: url, session: session, apiKey: apiKey)
    }

    private func enrichAudioJobsWithABCDEProgress(
        _ jobs: [RipJob],
        baseURL: URL,
        session: URLSession,
        apiKey: String
    ) async -> [RipJob] {
        var enriched: [RipJob] = []
        enriched.reserveCapacity(jobs.count)

        for job in jobs {
            let discUpper = job.discType?.uppercased() ?? ""
            let isAudioDisc = discUpper.contains("MUSIC") || discUpper.contains("AUDIO") || discUpper == "CD"
            let needsProgress = (job.progressPercent ?? 0) <= 0
            guard job.stage.isActive, isAudioDisc, needsProgress, let remoteFile = job.logfile, !remoteFile.isEmpty else {
                enriched.append(job)
                continue
            }

            if let abcde = await fetchABCDEProgress(remoteFile: remoteFile, baseURL: baseURL, session: session, apiKey: apiKey) {
                let lowerTitle = job.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let hasGenericTitle = lowerTitle.isEmpty || lowerTitle == "no title" || lowerTitle == "music" || lowerTitle.hasPrefix("disc job #")
                let mergedTitle = hasGenericTitle ? abcde.title : job.title
                enriched.append(RipJob(
                    id: job.id,
                    title: mergedTitle,
                    discType: job.discType ?? abcde.discType,
                    stage: abcde.stage,
                    progressPercent: abcde.progressPercent ?? job.progressPercent,
                    fps: job.fps,
                    eta: job.eta,
                    detailLine: abcde.detailLine ?? job.detailLine,
                    logfile: job.logfile,
                    updatedAt: job.updatedAt
                ))
            } else {
                enriched.append(job)
            }
        }
        return enriched
    }

    private func fetchABCDEProgress(
        remoteFile: String,
        baseURL: URL,
        session: URLSession,
        apiKey: String
    ) async -> RipJob? {
        for mode in ["full", "download"] {
            var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
            comps?.path = "/logreader"
            comps?.queryItems = [
                URLQueryItem(name: "logfile", value: remoteFile),
                URLQueryItem(name: "mode", value: mode)
            ]
            guard let readerURL = comps?.url else { continue }

            var request = URLRequest(url: readerURL)
            request.httpMethod = "GET"
            let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedKey.isEmpty {
                request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
                request.setValue(trimmedKey, forHTTPHeaderField: "X-API-Key")
            }

            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                continue
            }

            let text = String(decoding: data, as: UTF8.self)
            // Skip HTML login/error pages
            let trimmedStart = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if trimmedStart.hasPrefix("<!doctype") || trimmedStart.hasPrefix("<html") {
                continue
            }
            if let job = RipperParser.parseABCDELog(text, sourcePath: remoteFile) {
                return job
            }
        }
        return nil
    }

    public static func readTail(ofFileAtPath path: String, maxBytes: UInt64) throws -> String {
        let url = URL(fileURLWithPath: path)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        if fileSize > maxBytes {
            try handle.seek(toOffset: fileSize - maxBytes)
        } else {
            try handle.seek(toOffset: 0)
        }

        guard let data = try handle.readToEnd() else {
            return ""
        }
        return String(decoding: data, as: UTF8.self)
    }
}
