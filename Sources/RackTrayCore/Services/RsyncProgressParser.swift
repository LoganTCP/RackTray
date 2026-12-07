import Foundation

/// Incrementally parses macOS `openrsync` and GNU `rsync` `-avh --progress` stdout chunks.
public struct RsyncProgressParser: Sendable {
    public private(set) var progress = RsyncProgress()
    private var lineBuffer: String = ""
    private var lastCountedFile: String?

    private static let progressRegex = try? NSRegularExpression(
        pattern: #"^\s*([0-9][0-9.,]*[KMGTPB]?)\s+(\d+)%\s+([0-9.,]+[KMGTPB]?B?/s)\s+([0-9:]+)"#,
        options: [.caseInsensitive]
    )

    public init() {}

    public mutating func ingest(_ chunk: String) -> RsyncProgress {
        lineBuffer.append(chunk)

        // Split on both '\r' (carriage-return progress updates) and '\n' (new lines)
        while let delimiterIndex = lineBuffer.firstIndex(where: { $0 == "\r" || $0 == "\n" }) {
            let rawLine = String(lineBuffer[..<delimiterIndex])
            let nextIndex = lineBuffer.index(after: delimiterIndex)
            lineBuffer.removeSubrange(..<nextIndex)
            processLine(rawLine)
        }

        return progress
    }

    public mutating func ingestStderrLine(_ rawLine: String) -> RsyncProgress {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return progress }
        appendRecentLine(trimmed)
        return progress
    }

    public mutating func flush() -> RsyncProgress {
        if !lineBuffer.isEmpty {
            let remaining = lineBuffer
            lineBuffer.removeAll()
            processLine(remaining)
        }
        return progress
    }

    private mutating func processLine(_ rawLine: String) {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Check if it is a progress metrics line: e.g. "12.40M  45%   42.50MB/s    0:00:02"
        if let regex = Self.progressRegex,
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let bytesRange = Range(match.range(at: 1), in: trimmed),
           let pctRange = Range(match.range(at: 2), in: trimmed),
           let rateRange = Range(match.range(at: 3), in: trimmed),
           let etaRange = Range(match.range(at: 4), in: trimmed) {
            progress.transferredBytesText = String(trimmed[bytesRange])
            if let pct = Double(trimmed[pctRange]) {
                progress.filePercent = min(max(pct, 0), 100)
                if pct >= 100, let current = progress.currentFile, lastCountedFile != current {
                    progress.filesTransferredCount += 1
                    lastCountedFile = current
                }
            }
            progress.transferRate = String(trimmed[rateRange])
            progress.eta = String(trimmed[etaRange])
            return
        }

        // Append non-progress lines to rolling log
        appendRecentLine(trimmed)

        // Ignore rsync informational header/footer lines when detecting current file path
        let lower = trimmed.lowercased()
        let isMetaLine =
            lower.hasPrefix("building file list") ||
            lower.hasPrefix("sending incremental file list") ||
            lower.hasPrefix("transfer starting:") ||
            lower.hasPrefix("sent ") ||
            lower.hasPrefix("total size is ") ||
            lower.hasPrefix("created directory ") ||
            lower.hasPrefix("deleting ") ||
            lower.hasSuffix(" files to consider") ||
            lower.hasSuffix(" files...") ||
            trimmed == "./"

        if !isMetaLine && !trimmed.hasSuffix("/") {
            progress.currentFile = trimmed
            progress.filePercent = 0
        }
    }

    private mutating func appendRecentLine(_ line: String) {
        if progress.recentLines.last == line { return }
        progress.recentLines.append(line)
        if progress.recentLines.count > 40 {
            progress.recentLines.removeFirst(progress.recentLines.count - 40)
        }
    }
}
