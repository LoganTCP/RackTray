import Foundation

public enum EngramMonitorError: LocalizedError, Sendable {
    case disabled
    case notConfigured
    case invalidEndpointURL(String)
    case httpError(statusCode: Int)
    case lanAccessTimedOut
    case logFileNotFound(String)
    case sshFailed(exitCode: Int32, detail: String)

    public var errorDescription: String? {
        switch self {
        case .disabled:
            return "Engram instance is disabled."
        case .notConfigured:
            return "Engram connection details are incomplete."
        case .invalidEndpointURL(let raw):
            return "Invalid Engram endpoint URL: \(raw)"
        case .httpError(let status):
            return "Engram API returned HTTP \(status)."
        case .lanAccessTimedOut:
            return "Connection timed out. In Engram, enable Settings → Preferences → Network Access → Allow Access From Other Devices on My Network (LAN)."
        case .logFileNotFound(let path):
            return "Engram log file not found at \(path)"
        case .sshFailed(let code, let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "SSH command failed (exit \(code)). Verify SSH key auth & container name."
            }
            return "SSH error (\(code)): \(trimmed.components(separatedBy: .newlines).first ?? trimmed)"
        }
    }
}

public struct EngramPollResult: Sendable, Equatable {
    public let snapshot: EngramSnapshot
    public let newlyCompleted: [CompletedEngramEvent]
    public let newlyNeedsReview: [EngramReviewNeededEvent]

    public init(
        snapshot: EngramSnapshot,
        newlyCompleted: [CompletedEngramEvent],
        newlyNeedsReview: [EngramReviewNeededEvent]
    ) {
        self.snapshot = snapshot
        self.newlyCompleted = newlyCompleted
        self.newlyNeedsReview = newlyNeedsReview
    }
}

/// Polls one or more Engram (`Jsakkos/engram`) instances via:
/// 1. HTTP REST API (`/api/jobs` + `/api/jobs/{id}/titles`)
/// 2. SSH / Docker (`docker logs --tail 500 <container>` or remote `engram.log`)
/// 3. Local / mounted Log File (`~/.engram/engram.log`)
public actor EngramMonitorService {
    private var trackedActiveJobsByInstance: [UUID: [String: EngramJob]] = [:]
    private var notifiedCompletedByInstance: [UUID: Set<String>] = [:]
    private var notifiedReviewByInstance: [UUID: Set<String>] = [:]
    private var completedExpiryByInstance: [UUID: [String: Date]] = [:]

    public init() {}

    public func resetTracking() {
        trackedActiveJobsByInstance.removeAll()
        notifiedCompletedByInstance.removeAll()
        notifiedReviewByInstance.removeAll()
        completedExpiryByInstance.removeAll()
    }

    public func poll(instance: EngramInstanceConfig, apiKey: String) async throws -> EngramPollResult {
        guard instance.enabled else { throw EngramMonitorError.disabled }
        guard instance.isConfigured else { throw EngramMonitorError.notConfigured }

        let jobs: [EngramJob]
        let sourceDescription: String

        switch instance.mode {
        case .httpEndpoint:
            guard let baseURL = instance.resolvedBaseURL else {
                throw EngramMonitorError.invalidEndpointURL(instance.endpointURL)
            }
            jobs = try await fetchHTTPJobs(
                baseURL: baseURL,
                apiKey: apiKey,
                allowSelfSigned: instance.allowSelfSignedCerts
            )
            sourceDescription = baseURL.host ?? instance.endpointURL

        case .logFile:
            let expanded = NSString(string: instance.logPath.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expanded) else {
                throw EngramMonitorError.logFileNotFound(expanded)
            }
            let tailText = try RipperMonitorService.readTail(ofFileAtPath: expanded, maxBytes: 65_536)
            jobs = EngramParser.parseLoguruContent(tailText, sourcePath: expanded)
            sourceDescription = URL(fileURLWithPath: expanded).lastPathComponent

        case .sshDocker:
            let invocation = try Self.buildSSHInvocation(instance: instance)
            let output = try await runSSH(invocation)
            jobs = EngramParser.parseLoguruContent(output, sourcePath: invocation.sourceDescription)
            sourceDescription = invocation.sourceDescription
        }

        let now = Date()
        let transitions = evaluateTransitions(for: instance.id, from: jobs, now: now)
        let visibleJobs = filterDisplayJobs(for: instance.id, jobs: jobs, now: now)
        let snapshot = EngramSnapshot(jobs: visibleJobs, sourceDescription: sourceDescription, checkedAt: now)
        return EngramPollResult(
            snapshot: snapshot,
            newlyCompleted: transitions.completed,
            newlyNeedsReview: transitions.reviewNeeded
        )
    }

    public func testConnection(instance: EngramInstanceConfig, apiKey: String) async throws -> String {
        var copy = instance
        copy.enabled = true
        let start = ContinuousClock.now
        let result = try await poll(instance: copy, apiKey: apiKey)
        let elapsed = start.duration(to: .now)
        let ms = max(1, Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000))
        if let job = result.snapshot.primaryJob {
            let epText = job.currentEpisode.map { " · \($0)" } ?? ""
            return "Connected to \(result.snapshot.sourceDescription) (\(ms) ms) · \(job.stage.displayLabel): \(job.title)\(epText)"
        }
        return "Connected to \(result.snapshot.sourceDescription) (\(ms) ms) · Idle (waiting for disc)"
    }

    /// Evaluates active -> completed and -> review_needed transitions once per job ID.
    public func evaluateTransitions(
        for instanceID: UUID,
        from currentJobs: [EngramJob],
        now: Date = Date()
    ) -> (completed: [CompletedEngramEvent], reviewNeeded: [EngramReviewNeededEvent]) {
        var trackedActive = trackedActiveJobsByInstance[instanceID] ?? [:]
        var notifiedCompleted = notifiedCompletedByInstance[instanceID] ?? []
        var notifiedReview = notifiedReviewByInstance[instanceID] ?? []
        var expiryMap = completedExpiryByInstance[instanceID] ?? [:]

        var completedEvents: [CompletedEngramEvent] = []
        var reviewEvents: [EngramReviewNeededEvent] = []
        var nextActive: [String: EngramJob] = [:]

        let currentByID = Dictionary(uniqueKeysWithValues: currentJobs.map { ($0.id, $0) })

        for job in currentJobs {
            if job.stage.isActive {
                nextActive[job.id] = job
                notifiedCompleted.remove(job.id)
                notifiedReview.remove(job.id)
                expiryMap.removeValue(forKey: job.id)
            } else if job.stage == .reviewNeeded {
                if !notifiedReview.contains(job.id) {
                    notifiedReview.insert(job.id)
                    reviewEvents.append(EngramReviewNeededEvent(
                        jobID: job.id,
                        title: job.title,
                        reason: job.reviewReason,
                        triggeredAt: now
                    ))
                }
            } else if job.stage == .completed {
                let wasPreviouslyActive = trackedActive[job.id] != nil
                if wasPreviouslyActive && !notifiedCompleted.contains(job.id) {
                    notifiedCompleted.insert(job.id)
                    expiryMap[job.id] = now.addingTimeInterval(60)
                    completedEvents.append(CompletedEngramEvent(
                        jobID: job.id,
                        title: job.title,
                        contentType: job.contentType,
                        completedAt: now
                    ))
                }
            }
        }

        // If a previously active job vanished from `/api/jobs` without showing `completed`, notify once.
        for (oldID, previousJob) in trackedActive {
            if currentByID[oldID] == nil && !notifiedCompleted.contains(oldID) {
                notifiedCompleted.insert(oldID)
                completedEvents.append(CompletedEngramEvent(
                    jobID: oldID,
                    title: previousJob.title,
                    contentType: previousJob.contentType,
                    completedAt: now
                ))
            }
        }

        trackedActive = nextActive
        trackedActiveJobsByInstance[instanceID] = trackedActive
        notifiedCompletedByInstance[instanceID] = notifiedCompleted
        notifiedReviewByInstance[instanceID] = notifiedReview
        completedExpiryByInstance[instanceID] = expiryMap
        return (completedEvents, reviewEvents)
    }

    private func filterDisplayJobs(for instanceID: UUID, jobs: [EngramJob], now: Date) -> [EngramJob] {
        var expiryMap = completedExpiryByInstance[instanceID] ?? [:]
        expiryMap = expiryMap.filter { $0.value > now }
        completedExpiryByInstance[instanceID] = expiryMap

        return jobs.filter { job in
            if job.stage == .completed || job.stage == .failed || job.stage == .idle {
                if job.stage == .completed, let expiry = expiryMap[job.id], expiry > now {
                    return true
                }
                return false
            }
            return true
        }
    }

    // MARK: - SSH / Docker Command Builder

    public static func buildSSHInvocation(instance: EngramInstanceConfig) throws -> HandBrakeSSHInvocation {
        let target = instance.sshTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { throw EngramMonitorError.notConfigured }

        let remoteLog = instance.remoteLogPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let container = instance.dockerContainerName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remoteLog.isEmpty || !container.isEmpty else {
            throw EngramMonitorError.notConfigured
        }

        var args: [String] = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=5"
        ]

        if instance.sshPort > 0 && instance.sshPort != 22 {
            args.append(contentsOf: ["-p", String(instance.sshPort)])
        }

        let identity = NSString(string: instance.sshIdentityFile.trimmingCharacters(in: .whitespacesAndNewlines))
            .expandingTildeInPath
        if !identity.isEmpty {
            args.append(contentsOf: ["-i", identity])
        }

        args.append(target)

        let shortHost: String
        if let at = target.lastIndex(of: "@") {
            shortHost = String(target[target.index(after: at)...])
        } else {
            shortHost = target
        }

        let remoteCommand: String
        let label: String
        if !remoteLog.isEmpty {
            remoteCommand = "tail -n 500 \(HandBrakeMonitorService.shellQuote(remoteLog))"
            label = "\(shortHost):\(URL(fileURLWithPath: remoteLog).lastPathComponent)"
        } else {
            remoteCommand = "docker logs --tail 500 \(HandBrakeMonitorService.shellQuote(container)) 2>&1"
            label = "\(shortHost)/\(container)"
        }

        args.append(remoteCommand)
        return HandBrakeSSHInvocation(
            executablePath: "/usr/bin/ssh",
            arguments: args,
            sourceDescription: label
        )
    }

    // MARK: - Private I/O

    private func fetchHTTPJobs(baseURL: URL, apiKey: String, allowSelfSigned: Bool) async throws -> [EngramJob] {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        let delegate = SelfSignedTLSDelegate(allowedHost: baseURL.host, allowSelfSigned: allowSelfSigned)
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        guard let jobsURL = URL(string: "/api/jobs", relativeTo: baseURL)?.absoluteURL else {
            throw EngramMonitorError.invalidEndpointURL(baseURL.absoluteString)
        }

        var request = URLRequest(url: jobsURL)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAPIKey(apiKey, to: &request)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError where urlError.code == .timedOut || urlError.code == .cannotConnectToHost {
            throw EngramMonitorError.lanAccessTimedOut
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw EngramMonitorError.httpError(statusCode: http.statusCode)
        }

        let parsed = try EngramParser.parseJobsJSON(data)

        // Enrich active and review-needed jobs with `/api/jobs/{id}/titles` for episode & remaining count
        var enriched: [EngramJob] = []
        enriched.reserveCapacity(parsed.count)

        for job in parsed {
            guard job.stage.isActive || job.stage == .reviewNeeded else {
                enriched.append(job)
                continue
            }

            if let titles = await fetchTitles(jobID: job.id, baseURL: baseURL, session: session, apiKey: apiKey) {
                enriched.append(EngramParser.enrichJob(job, with: titles))
            } else {
                enriched.append(job)
            }
        }
        return enriched
    }

    private func fetchTitles(
        jobID: String,
        baseURL: URL,
        session: URLSession,
        apiKey: String
    ) async -> [EngramTitleInfo]? {
        let encodedID = jobID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? jobID
        guard let titlesURL = URL(string: "/api/jobs/\(encodedID)/titles", relativeTo: baseURL)?.absoluteURL else {
            return nil
        }

        var request = URLRequest(url: titlesURL)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAPIKey(apiKey, to: &request)

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }

        return try? EngramParser.parseTitlesJSON(data)
    }

    private func applyAPIKey(_ apiKey: String, to request: inout URLRequest) {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
        request.setValue(trimmed, forHTTPHeaderField: "X-API-Key")
    }

    private func runSSH(_ invocation: HandBrakeSSHInvocation) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: invocation.executablePath)
            process.arguments = invocation.arguments

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let outBox = EngramDataBox()
            let errBox = EngramDataBox()

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty { outBox.append(data) }
            }
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty { errBox.append(data) }
            }

            process.terminationHandler = { proc in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil

                if let remOut = try? stdoutPipe.fileHandleForReading.readToEnd(), !remOut.isEmpty {
                    outBox.append(remOut)
                }
                if let remErr = try? stderrPipe.fileHandleForReading.readToEnd(), !remErr.isEmpty {
                    errBox.append(remErr)
                }

                if proc.terminationStatus == 0 {
                    continuation.resume(returning: String(decoding: outBox.data, as: UTF8.self))
                } else {
                    let errStr = String(decoding: errBox.data, as: UTF8.self)
                    let outStr = String(decoding: outBox.data, as: UTF8.self)
                    continuation.resume(throwing: EngramMonitorError.sshFailed(
                        exitCode: proc.terminationStatus,
                        detail: errStr.isEmpty ? outStr : errStr
                    ))
                }
            }

            do {
                try process.run()
            } catch {
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}

private final class EngramDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(chunk)
    }
}
