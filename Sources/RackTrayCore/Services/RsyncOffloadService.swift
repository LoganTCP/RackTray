import Foundation

public enum RsyncRunEvent: Sendable {
    case progress(RsyncProgress)
    case completed(summary: String, filesCount: Int)
    case cancelled
    case failed(String)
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
        onEvent: @escaping @Sendable (RsyncRunEvent) -> Void
    ) async {
        guard activeProcess?.isRunning != true else {
            onEvent(.failed("An offload transfer is already running."))
            return
        }

        let invocation: RsyncInvocation
        do {
            invocation = try RsyncCommandBuilder.build(config: config, validateFilesystem: true)
        } catch {
            onEvent(.failed(error.localizedDescription))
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
                    stderrBox.append(String(decoding: remainingErr, as: UTF8.self))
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

        if exitStatus == 0 {
            let summaryLine = finalProgress.recentLines.last(where: { $0.lowercased().hasPrefix("sent ") })
                ?? (finalProgress.filesTransferredCount > 0
                    ? "Synced \(finalProgress.filesTransferredCount) file(s)"
                    : "Destination already up to date")
            onEvent(.completed(summary: summaryLine, filesCount: finalProgress.filesTransferredCount))
        } else {
            let errLines = stderrBox.text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let stdoutFallback = finalProgress.recentLines.last(where: { !$0.isEmpty })
            let message = errLines.first ?? stdoutFallback ?? "rsync exited with status \(exitStatus)"
            onEvent(.failed(message))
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
