import Foundation

public enum HandBrakeMonitorError: LocalizedError, Sendable {
    case disabled
    case notConfigured
    case invalidEndpointURL(String)
    case httpError(statusCode: Int)
    case logFileNotFound(String)
    case sshFailed(exitCode: Int32, detail: String)

    public var errorDescription: String? {
        switch self {
        case .disabled:
            return "Separate HandBrake server is disabled."
        case .notConfigured:
            return "HandBrake server connection details are incomplete."
        case .invalidEndpointURL(let raw):
            return "Invalid HandBrake endpoint URL: \(raw)"
        case .httpError(let status):
            return "HandBrake endpoint returned HTTP \(status)."
        case .logFileNotFound(let path):
            return "HandBrake log file not found at \(path)"
        case .sshFailed(let code, let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "SSH command failed (exit \(code)). Verify SSH key auth & container name."
            }
            return "SSH error (\(code)): \(trimmed.components(separatedBy: .newlines).first ?? trimmed)"
        }
    }
}

public struct HandBrakeSSHInvocation: Sendable, Equatable {
    public let executablePath: String
    public let arguments: [String]
    public let sourceDescription: String
}

/// Polls dedicated HandBrake server(s) (including multiple Docker containers on the same SSH host), supporting:
/// 1. SSH / Docker (`docker logs --tail 500 <container>` or remote log file via SSH)
/// 2. HTTP JSON status endpoint
/// 3. Local / mounted SMB log file
public actor HandBrakeMonitorService {
    private var trackedActiveJobsByInstance: [UUID: [String: RipJob]] = [:]
    private var notifiedCompletedByInstance: [UUID: Set<String>] = [:]
    /// Keeps freshly completed HandBrake jobs visible for 60 seconds before falling back to idle
    /// (and avoids showing stale historical completions forever from old docker logs).
    private var completedExpiryByInstance: [UUID: [String: Date]] = [:]

    public init() {}

    public func resetTracking() {
        trackedActiveJobsByInstance.removeAll()
        notifiedCompletedByInstance.removeAll()
        completedExpiryByInstance.removeAll()
    }

    public func poll(instance: HandBrakeInstanceConfig, apiKey: String) async throws -> RipperPollResult {
        try await poll(instanceID: instance.id, config: instance.asHandBrakeConfig, apiKey: apiKey)
    }

    public func poll(config: HandBrakeConfig, apiKey: String) async throws -> RipperPollResult {
        try await poll(instanceID: HandBrakeInstanceConfig.legacyMigratedID, config: config, apiKey: apiKey)
    }

    public func poll(instanceID: UUID, config: HandBrakeConfig, apiKey: String) async throws -> RipperPollResult {
        guard config.enabled else { throw HandBrakeMonitorError.disabled }
        guard config.isConfigured else { throw HandBrakeMonitorError.notConfigured }

        let jobs: [RipJob]
        let sourceDescription: String

        switch config.mode {
        case .httpEndpoint:
            let trimmed = config.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
                throw HandBrakeMonitorError.invalidEndpointURL(trimmed)
            }
            jobs = try await fetchHTTPJobs(url: url, apiKey: apiKey, allowSelfSigned: config.allowSelfSignedCerts)
            sourceDescription = url.host ?? trimmed

        case .logFile:
            let expanded = NSString(string: config.logPath.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expanded) else {
                throw HandBrakeMonitorError.logFileNotFound(expanded)
            }
            let tailText = try RipperMonitorService.readTail(ofFileAtPath: expanded, maxBytes: 65_536)
            jobs = RipperParser.parseLogContent(tailText, sourcePath: "hb:\(expanded)")
            sourceDescription = URL(fileURLWithPath: expanded).lastPathComponent

        case .sshDocker:
            let invocation = try Self.buildSSHInvocation(config: config)
            let output = try await runSSH(invocation)
            jobs = RipperParser.parseLogContent(output, sourcePath: "hb-ssh:\(invocation.sourceDescription)")
            sourceDescription = invocation.sourceDescription
        }

        let now = Date()
        let completed = evaluateCompletions(for: instanceID, from: jobs, now: now)
        let visibleJobs = filterDisplayJobs(for: instanceID, jobs: jobs, now: now)
        let snapshot = RipperSnapshot(jobs: visibleJobs, sourceDescription: sourceDescription, checkedAt: now)
        return RipperPollResult(snapshot: snapshot, newlyCompleted: completed)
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

    public func testConnection(instance: HandBrakeInstanceConfig, apiKey: String) async throws -> String {
        var testConfig = instance.asHandBrakeConfig
        testConfig.enabled = true
        return try await testConnection(instanceID: instance.id, config: testConfig, apiKey: apiKey)
    }

    public func testConnection(config: HandBrakeConfig, apiKey: String) async throws -> String {
        try await testConnection(instanceID: HandBrakeInstanceConfig.legacyMigratedID, config: config, apiKey: apiKey)
    }

    private func testConnection(instanceID: UUID, config: HandBrakeConfig, apiKey: String) async throws -> String {
        let start = ContinuousClock.now
        let result = try await poll(instanceID: instanceID, config: config, apiKey: apiKey)
        let elapsed = start.duration(to: .now)
        let ms = max(1, Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000))
        if let job = result.snapshot.primaryJob {
            return "Connected to \(result.snapshot.sourceDescription) (\(ms) ms) · \(job.stage.displayLabel): \(job.title)"
        }
        return "Connected to \(result.snapshot.sourceDescription) (\(ms) ms) · Idle (no active encode)"
    }

    /// Evaluates active -> completed (or active -> removed) transitions for HandBrake jobs independently of ARM.
    public func evaluateCompletions(from currentJobs: [RipJob], now: Date = Date()) -> [CompletedRipEvent] {
        evaluateCompletions(for: HandBrakeInstanceConfig.legacyMigratedID, from: currentJobs, now: now)
    }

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

    // MARK: - SSH / Docker Command Builder

    public static func buildSSHInvocation(config: HandBrakeConfig) throws -> HandBrakeSSHInvocation {
        let target = config.sshTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { throw HandBrakeMonitorError.notConfigured }

        let remoteLog = config.remoteLogPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let container = config.dockerContainerName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remoteLog.isEmpty || !container.isEmpty else {
            throw HandBrakeMonitorError.notConfigured
        }

        var args: [String] = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=5"
        ]

        if config.sshPort > 0 && config.sshPort != 22 {
            args.append(contentsOf: ["-p", String(config.sshPort)])
        }

        let identity = NSString(string: config.sshIdentityFile.trimmingCharacters(in: .whitespacesAndNewlines))
            .expandingTildeInPath
        if !identity.isEmpty {
            args.append(contentsOf: ["-i", identity])
        }

        args.append(target)

        let remoteCommand: String
        let label: String
        if !remoteLog.isEmpty {
            remoteCommand = "tail -n 500 \(shellQuote(remoteLog))"
            label = "\(shortHost(target)):\(URL(fileURLWithPath: remoteLog).lastPathComponent)"
        } else {
            // Merge docker stderr & stdout with generous 500-line tail headroom for long encodes
            remoteCommand = "docker logs --tail 500 \(shellQuote(container)) 2>&1"
            label = "\(shortHost(target))/\(container)"
        }

        args.append(remoteCommand)

        return HandBrakeSSHInvocation(
            executablePath: "/usr/bin/ssh",
            arguments: args,
            sourceDescription: label
        )
    }

    public static func shellQuote(_ raw: String) -> String {
        "'" + raw.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func shortHost(_ sshTarget: String) -> String {
        if let at = sshTarget.lastIndex(of: "@") {
            return String(sshTarget[sshTarget.index(after: at)...])
        }
        return sshTarget
    }

    // MARK: - Execution Helpers

    private func fetchHTTPJobs(url: URL, apiKey: String, allowSelfSigned: Bool) async throws -> [RipJob] {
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
            throw HandBrakeMonitorError.httpError(statusCode: http.statusCode)
        }

        // Try JSON first; if the HTTP endpoint serves raw plain-text logs, fall back to log parsing!
        if let jobs = try? RipperParser.parseARMJSON(data) {
            return jobs
        }
        let text = String(decoding: data, as: UTF8.self)
        return RipperParser.parseLogContent(text, sourcePath: url.absoluteString)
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

            let outBox = DataBox()
            let errBox = DataBox()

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
                    continuation.resume(throwing: HandBrakeMonitorError.sshFailed(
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

private final class DataBox: @unchecked Sendable {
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
