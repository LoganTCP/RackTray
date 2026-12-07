import Foundation

public enum RsyncRunEvent: Sendable {
    case progress(RsyncProgress)
    case completed(summary: String, filesCount: Int, skippedItems: [RsyncSkippedItem])
    case cancelled
    case failed(message: String, troubleItems: [RsyncSkippedItem], errorLog: [String])
}

/// Parses macOS `openrsync` and GNU `rsync` stderr diagnostics to extract unreadable/skipped
/// file paths and surface the most actionable failure message.
public enum RsyncErrorParser {
    // macOS openrsync:
    //   rsync(46286): warning: /Users/me/Library/CallHistoryTransactions: unreadable directory: Operation not permitted
    //   rsync(46703): error: /Users/me/foo/bar.txt: open (2) in /cwd: Permission denied
    private static let openRsyncPathRegex = try? NSRegularExpression(
        pattern: #"^rsync(?:\(\d+\))?:\s*(?:warning|error):\s*(.+?):\s*(.+)$"#,
        options: [.caseInsensitive]
    )

    // GNU rsync:
    //   rsync: [sender] opendir "/Users/me/Library/Safari" failed: Operation not permitted (1)
    //   rsync: send_files failed to open "/Users/me/file": Permission denied (13)
    //   file has vanished: "/Users/me/Library/Caches/tmp"
    private static let quotedPathRegex = try? NSRegularExpression(
        pattern: #""([^"]+)"(?:\s*failed)?(?::\s*(.+))?$"#,
        options: [.caseInsensitive]
    )

    public static func extractTroubleItems(
        fromStderrLines lines: [String],
        sourcePath: String
    ) -> [RsyncSkippedItem] {
        var items: [RsyncSkippedItem] = []
        var seenPatterns = Set<String>()

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let lower = line.lowercased()

            // Skip generic wrapper/summary stderr lines that don't identify a specific path
            if lower.contains("exited with status") ||
               lower.contains("some files/attrs were not transferred") ||
               lower.contains("some files vanished before they could be transferred") ||
               lower.hasPrefix("rsync error:") ||
               lower.hasPrefix("ssh:") {
                continue
            }

            var extractedPath: String?
            var extractedReason: String?

            // 1. GNU rsync quoted paths ("/path/to/file")
            if let regex = quotedPathRegex,
               let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let pathRange = Range(match.range(at: 1), in: line) {
                extractedPath = String(line[pathRange])
                if match.range(at: 2).location != NSNotFound,
                   let reasonRange = Range(match.range(at: 2), in: line) {
                    extractedReason = String(line[reasonRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if lower.contains("vanished") {
                    extractedReason = "File vanished during transfer"
                }
            }

            // 2. macOS openrsync `rsync(PID): warning/error: <path>: <detail>`
            if extractedPath == nil,
               let regex = openRsyncPathRegex,
               let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let pathRange = Range(match.range(at: 1), in: line),
               let detailRange = Range(match.range(at: 2), in: line) {
                let candidate = String(line[pathRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let detail = String(line[detailRange]).trimmingCharacters(in: .whitespacesAndNewlines)

                // Guard against non-path tokens like `child 1234` or `client`
                if candidate.hasPrefix("/") || candidate.hasPrefix("~") || candidate.contains("/") {
                    extractedPath = candidate
                    // Prefer the trailing human reason (e.g. "Operation not permitted")
                    if let lastColon = detail.lastIndex(of: ":") {
                        let tail = String(detail[detail.index(after: lastColon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        extractedReason = tail.isEmpty ? detail : tail
                    } else {
                        extractedReason = detail
                    }
                }
            }

            guard let rawPath = extractedPath?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawPath.isEmpty else {
                continue
            }

            let pattern = RsyncCommandBuilder.relativeExcludePattern(forPath: rawPath, sourcePath: sourcePath)
            guard !pattern.isEmpty, seenPatterns.insert(pattern).inserted else { continue }

            items.append(RsyncSkippedItem(
                pattern: pattern,
                rawPath: rawPath,
                reason: extractedReason ?? "Unreadable or skipped"
            ))
        }

        return items
    }

    public static func bestFailureMessage(
        fromStderrLines lines: [String],
        stdoutFallback: String?,
        exitStatus: Int32
    ) -> String {
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // Filter out generic child exit wrappers when more specific lines exist
        let specific = cleaned.filter { line in
            let lower = line.lowercased()
            return !lower.contains("exited with status")
        }
        let pool = specific.isEmpty ? cleaned : specific

        // Prefer an explicit fatal/error/SSH line over an earlier non-fatal warning line
        if let fatalLine = pool.last(where: { line in
            let lower = line.lowercased()
            return lower.contains(": error:") ||
                   lower.hasPrefix("rsync error:") ||
                   lower.hasPrefix("ssh:") ||
                   lower.contains("connection refused") ||
                   lower.contains("connection closed") ||
                   lower.contains("permission denied (publickey") ||
                   lower.contains("no route to host") ||
                   lower.contains("broken pipe")
        }) {
            return fatalLine
        }

        if let first = pool.first {
            if pool.count > 1 {
                return "\(first) (+\(pool.count - 1) more)"
            }
            return first
        }

        return stdoutFallback ?? "rsync exited with status \(exitStatus)"
    }
}

/// Manages a single active one-way `rsync -avh --progress` child process with live streaming and cancellation.
public actor RsyncOffloadService {
    private var activeProcess: Process?
    private var wasCancelled = false

    public init() {}

    public func isRunning() -> Bool {
        activeProcess?.isRunning == true
    }

    public func cancel() {
        wasCancelled = true
        guard let process = activeProcess, process.isRunning else { return }
        process.terminate()
    }

    public func runOffload(
        config: OffloadConfig,
        mode: OffloadTransferMode = .oneWayBackup,
        onEvent: @escaping @Sendable (RsyncRunEvent) -> Void
    ) async {
        guard activeProcess?.isRunning != true else {
            onEvent(.failed(message: "An offload transfer is already running.", troubleItems: [], errorLog: []))
            return
        }

        let invocation: RsyncInvocation
        do {
            switch mode {
            case .oneWayBackup:
                invocation = try RsyncCommandBuilder.build(config: config, validateFilesystem: true)
            case .serverCleanup:
                invocation = try RsyncCommandBuilder.buildCleanupSync(config: config, validateFilesystem: true)
            }
        } catch {
            onEvent(.failed(message: error.localizedDescription, troubleItems: [], errorLog: []))
            return
        }

        wasCancelled = false

        let process = Process()
        process.executableURL = URL(fileURLWithPath: invocation.executablePath)
        process.arguments = invocation.arguments

        // Ensure predictable C/UTF-8 formatting for rsync numeric output
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let parserBox = ParserBox()
        let stderrBox = ErrorBufferBox()

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let chunk = String(decoding: data, as: UTF8.self)
            let updated = parserBox.ingest(chunk)
            onEvent(.progress(updated))
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let chunk = String(decoding: data, as: UTF8.self)
            stderrBox.append(chunk)
            for line in chunk.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    let updated = parserBox.ingestStderrLine(trimmed)
                    onEvent(.progress(updated))
                }
            }
        }

        activeProcess = process

        let exitStatus: Int32 = await withCheckedContinuation { continuation in
            process.terminationHandler = { proc in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil

                // Drain any remaining buffered bytes
                if let remainingOut = try? stdoutPipe.fileHandleForReading.readToEnd(), !remainingOut.isEmpty {
                    let updated = parserBox.ingest(String(decoding: remainingOut, as: UTF8.self))
                    onEvent(.progress(updated))
                }
                if let remainingErr = try? stderrPipe.fileHandleForReading.readToEnd(), !remainingErr.isEmpty {
                    let text = String(decoding: remainingErr, as: UTF8.self)
                    stderrBox.append(text)
                    for line in text.components(separatedBy: .newlines) {
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            let updated = parserBox.ingestStderrLine(trimmed)
                            onEvent(.progress(updated))
                        }
                    }
                }

                continuation.resume(returning: proc.terminationStatus)
            }

            do {
                try process.run()
            } catch {
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                stderrBox.append(error.localizedDescription)
                continuation.resume(returning: -1)
            }
        }

        let cancelled = wasCancelled
        activeProcess = nil
        wasCancelled = false

        let finalProgress = parserBox.flush()

        if cancelled {
            onEvent(.cancelled)
            return
        }

        let errLines = stderrBox.text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let troubleItems = RsyncErrorParser.extractTroubleItems(
            fromStderrLines: errLines,
            sourcePath: config.sourcePath
        )

        let summaryLine = finalProgress.recentLines.last(where: { $0.lowercased().hasPrefix("sent ") })

        if exitStatus == 0 {
            let summary: String
            if mode == .serverCleanup {
                var parts: [String] = []
                if finalProgress.deletedItemsCount > 0 {
                    parts.append("Removed \(finalProgress.deletedItemsCount) stale item(s)")
                }
                if finalProgress.filesTransferredCount > 0 {
                    parts.append("Synced \(finalProgress.filesTransferredCount) file(s)")
                }
                summary = parts.isEmpty
                    ? "Server copy already clean"
                    : parts.joined(separator: " · ")
            } else {
                summary = summaryLine
                    ?? (finalProgress.filesTransferredCount > 0
                        ? "Synced \(finalProgress.filesTransferredCount) file(s)"
                        : "Destination already up to date")
            }
            onEvent(.completed(summary: summary, filesCount: finalProgress.filesTransferredCount, skippedItems: []))
        } else if (exitStatus == 23 || exitStatus == 24) && summaryLine != nil {
            // rsync completed the transfer phase and printed its final `sent ...` summary,
            // only skipping unreadable/vanished items along the way.
            let skipCount = max(troubleItems.count, 1)
            let base: String
            if mode == .serverCleanup {
                base = finalProgress.deletedItemsCount > 0
                    ? "Removed \(finalProgress.deletedItemsCount) item(s)"
                    : "Cleanup finished"
            } else {
                base = finalProgress.filesTransferredCount > 0
                    ? "Synced \(finalProgress.filesTransferredCount) file(s)"
                    : "Transfer finished"
            }
            let summary = "\(base) · \(skipCount) skipped"
            onEvent(.completed(summary: summary, filesCount: finalProgress.filesTransferredCount, skippedItems: troubleItems))
        } else {
            let stdoutFallback = finalProgress.recentLines.last(where: { !$0.isEmpty })
            let message = RsyncErrorParser.bestFailureMessage(
                fromStderrLines: errLines,
                stdoutFallback: stdoutFallback,
                exitStatus: exitStatus
            )
            onEvent(.failed(
                message: message,
                troubleItems: troubleItems,
                errorLog: Array(errLines.suffix(20))
            ))
        }
    }
}

private final class ParserBox: @unchecked Sendable {
    private let lock = NSLock()
    private var parser = RsyncProgressParser()

    func ingest(_ chunk: String) -> RsyncProgress {
        lock.lock()
        defer { lock.unlock() }
        return parser.ingest(chunk)
    }

    func ingestStderrLine(_ line: String) -> RsyncProgress {
        lock.lock()
        defer { lock.unlock() }
        return parser.ingestStderrLine(line)
    }

    func flush() -> RsyncProgress {
        lock.lock()
        defer { lock.unlock() }
        return parser.flush()
    }
}

private final class ErrorBufferBox: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }

    func append(_ chunk: String) {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(chunk)
    }
}
