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

    // macOS openrsync header: "Transfer starting: 13 files"
    private static let transferStartingRegex = try? NSRegularExpression(
        pattern: #"^transfer starting:\s+(\d+)\s+files?"#,
        options: [.caseInsensitive]
    )

    // GNU rsync header: "1234 files to consider"
    private static let filesToConsiderRegex = try? NSRegularExpression(
        pattern: #"^(\d+)\s+files\s+to\s+consider$"#,
        options: [.caseInsensitive]
    )

    // macOS openrsync counts UP: "(xfer#1, to-check=1/13)" -> 0-based index / total (so checked = min(a + 1, total))
    private static let openRsyncToCheckRegex = try? NSRegularExpression(
        pattern: #"to-check=(\d+)/(\d+)"#,
        options: [.caseInsensitive]
    )

    // GNU rsync counts DOWN: "(xfr#1, to-chk=10/12)" or "(xfr#1, ir-chk=10/12)" -> remaining / total
    private static let gnuRsyncToChkRegex = try? NSRegularExpression(
        pattern: #"(?:to-chk|ir-chk)=(\d+)/(\d+)"#,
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

        // Check if it is a progress metrics line: e.g. "12.40M  45%   42.50MB/s    0:00:02 (xfer#1, to-check=6/13)"
        if let regex = Self.progressRegex,
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let bytesRange = Range(match.range(at: 1), in: trimmed),
           let pctRange = Range(match.range(at: 2), in: trimmed),
           let rateRange = Range(match.range(at: 3), in: trimmed),
           let etaRange = Range(match.range(at: 4), in: trimmed) {
            progress.transferredBytesText = String(trimmed[bytesRange])
            let pctValue = Double(trimmed[pctRange]).map { min(max($0, 0), 100) }
            if let pct = pctValue {
                progress.filePercent = pct
            }
            progress.transferRate = String(trimmed[rateRange])
            progress.eta = String(trimmed[etaRange])

            let range = NSRange(trimmed.startIndex..., in: trimmed)
            var matchedCheckToken = false

            if let openRegex = Self.openRsyncToCheckRegex,
               let checkMatch = openRegex.firstMatch(in: trimmed, range: range),
               let idxRange = Range(checkMatch.range(at: 1), in: trimmed),
               let totalRange = Range(checkMatch.range(at: 2), in: trimmed),
               let idx = Int(trimmed[idxRange]),
               let total = Int(trimmed[totalRange]),
               total > 0 {
                progress.totalItemsCount = total
                progress.checkedItemsCount = min(max(idx + 1, 0), total)
                matchedCheckToken = true
            } else if let gnuRegex = Self.gnuRsyncToChkRegex,
                      let checkMatch = gnuRegex.firstMatch(in: trimmed, range: range),
                      let remRange = Range(checkMatch.range(at: 1), in: trimmed),
                      let totalRange = Range(checkMatch.range(at: 2), in: trimmed),
                      let remaining = Int(trimmed[remRange]),
                      let total = Int(trimmed[totalRange]),
                      total > 0 {
                progress.totalItemsCount = total
                progress.checkedItemsCount = min(max(total - remaining, 0), total)
                matchedCheckToken = true
            }

            if let pct = pctValue, pct >= 100, let current = progress.currentFile, lastCountedFile != current {
                progress.filesTransferredCount += 1
                lastCountedFile = current
                if !matchedCheckToken, let total = progress.totalItemsCount {
                    progress.checkedItemsCount = min(progress.checkedItemsCount + 1, total)
                }
            }

            recomputeTotalPercent(includePartialCurrentFile: !matchedCheckToken)
            return
        }

        // Append non-progress lines to rolling log
        appendRecentLine(trimmed)

        // Capture total item count from openrsync ("Transfer starting: N files") or GNU rsync ("N files to consider")
        let fullRange = NSRange(trimmed.startIndex..., in: trimmed)
        if let startRegex = Self.transferStartingRegex,
           let match = startRegex.firstMatch(in: trimmed, range: fullRange),
           let countRange = Range(match.range(at: 1), in: trimmed),
           let total = Int(trimmed[countRange]),
           total > 0 {
            progress.totalItemsCount = total
            recomputeTotalPercent(includePartialCurrentFile: false)
            return
        }
        if let considerRegex = Self.filesToConsiderRegex,
           let match = considerRegex.firstMatch(in: trimmed, range: fullRange),
           let countRange = Range(match.range(at: 1), in: trimmed),
           let total = Int(trimmed[countRange]),
           total > 0 {
            progress.totalItemsCount = total
            recomputeTotalPercent(includePartialCurrentFile: false)
            return
        }

        // Track deleted items during explicit one-time server cleanup (`--delete --delete-excluded`)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("deleting ") {
            progress.deletedItemsCount += 1
            progress.currentFile = trimmed
            return
        }

        // Ignore rsync informational header/footer lines when detecting current file path
        let isMetaLine =
            lower.hasPrefix("building file list") ||
            lower.hasPrefix("sending incremental file list") ||
            lower.hasPrefix("transfer starting:") ||
            lower.hasPrefix("sent ") ||
            lower.hasPrefix("total size is ") ||
            lower.hasPrefix("created directory ") ||
            lower.hasSuffix(" files to consider") ||
            lower.hasSuffix(" files...") ||
            trimmed == "./"

        if !isMetaLine && !trimmed.hasSuffix("/") {
            progress.currentFile = trimmed
            progress.filePercent = 0
            recomputeTotalPercent(includePartialCurrentFile: false)
        }
    }

    private mutating func recomputeTotalPercent(includePartialCurrentFile: Bool) {
        guard let total = progress.totalItemsCount, total > 0 else {
            progress.totalPercent = nil
            return
        }
        var effective = Double(min(progress.checkedItemsCount, total))
        if includePartialCurrentFile,
           let filePct = progress.filePercent,
           filePct > 0 && filePct < 100,
           progress.checkedItemsCount < total {
            effective = min(effective + (filePct / 100.0), Double(total))
        }
        progress.totalPercent = min(max((effective / Double(total)) * 100.0, 0), 100)
    }

    private mutating func appendRecentLine(_ line: String) {
        if progress.recentLines.last == line { return }
        progress.recentLines.append(line)
        if progress.recentLines.count > 40 {
            progress.recentLines.removeFirst(progress.recentLines.count - 40)
        }
    }
}
