import Foundation

/// Parses Engram (`Jsakkos/engram`) REST API payloads (`/api/jobs` + `/api/jobs/{id}/titles`)
/// and Loguru log output (`YYYY-MM-DD HH:MM:SS | LEVEL | job=<id> | module:func:line - message`).
public enum EngramParser {
    // MARK: - HTTP JSON API Parsing

    public static func parseJobsJSON(_ data: Data, now: Date = Date()) throws -> [EngramJob] {
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        var jobDicts: [[String: Any]] = []

        if let array = jsonObject as? [[String: Any]] {
            jobDicts = array
        } else if let root = jsonObject as? [String: Any] {
            if let jobs = root["jobs"] as? [[String: Any]] {
                jobDicts = jobs
            } else if root["state"] != nil || root["id"] != nil {
                jobDicts = [root]
            }
        }

        return jobDicts.compactMap { parseJobDict($0, now: now) }
    }

    public static func parseTitlesJSON(_ data: Data) throws -> [EngramTitleInfo] {
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        let dicts: [[String: Any]]
        if let arr = jsonObject as? [[String: Any]] {
            dicts = arr
        } else if let root = jsonObject as? [String: Any], let arr = root["titles"] as? [[String: Any]] {
            dicts = arr
        } else {
            return []
        }

        return dicts.compactMap { dict in
            guard let titleIndex = parseInt(dict["title_index"]) else { return nil }
            let isSelected = (dict["is_selected"] as? Bool) ?? true
            let state = (dict["state"] as? String)?.lowercased() ?? "pending"
            let matchedEpisode = nonEmptyString(dict["matched_episode"])
            let outputFilename = nonEmptyString(dict["output_filename"])
            let isExtra = (dict["is_extra"] as? Bool) ?? false
            return EngramTitleInfo(
                titleIndex: titleIndex,
                isSelected: isSelected,
                state: state,
                matchedEpisode: matchedEpisode,
                outputFilename: outputFilename,
                isExtra: isExtra
            )
        }
    }

    /// Enriches a parsed Engram job with `/api/jobs/{id}/titles` data to surface the
    /// active/latest TV episode (`S01E03`) and remaining episodes count.
    public static func enrichJob(_ job: EngramJob, with titles: [EngramTitleInfo]) -> EngramJob {
        guard !titles.isEmpty else { return job }

        let primarySelected = titles.filter { $0.isSelected && $0.state != "skipped" && !$0.isExtra }
        let selected = primarySelected.isEmpty
            ? titles.filter { $0.isSelected && $0.state != "skipped" }
            : primarySelected

        let activeTitle = selected.first(where: { $0.state == "ripping" || $0.state == "matching" })
        let reviewTitle = selected.first(where: { $0.state == "review" })
        let latestMatched = selected.last(where: { $0.matchedEpisode != nil })

        let currentEpisode: String?
        if let ep = activeTitle?.matchedEpisode {
            currentEpisode = ep
        } else if let ep = reviewTitle?.matchedEpisode, job.stage == .reviewNeeded {
            currentEpisode = ep
        } else if let ep = latestMatched?.matchedEpisode {
            currentEpisode = ep
        } else {
            currentEpisode = job.currentEpisode
        }

        // Remaining episodes/titles still waiting to finish (excluding the one currently actively ripping/matching)
        let pendingStates: Set<String> = ["pending", "queued"]
        let unfinishedStates: Set<String> = ["pending", "queued", "ripping", "matching"]
        let pendingCount = selected.filter { pendingStates.contains($0.state) }.count
        let unfinishedCount = selected.filter { unfinishedStates.contains($0.state) }.count

        let remainingCount: Int?
        if !selected.isEmpty {
            if activeTitle != nil {
                remainingCount = max(0, unfinishedCount - 1)
            } else if job.stage.isActive {
                remainingCount = pendingCount
            } else if job.stage == .reviewNeeded {
                let reviewPending = selected.filter { $0.state == "review" || pendingStates.contains($0.state) }.count
                remainingCount = reviewPending
            } else {
                remainingCount = 0
            }
        } else {
            remainingCount = job.remainingEpisodesCount
        }

        let effectiveTotal = (job.totalTitles ?? 0) > 0 ? job.totalTitles : (selected.isEmpty ? nil : selected.count)
        let effectiveCurrent: Int?
        if let cur = job.currentTitle, cur > 0 {
            effectiveCurrent = cur
        } else if let activeTitle, let pos = selected.firstIndex(where: { $0.titleIndex == activeTitle.titleIndex }) {
            effectiveCurrent = pos + 1
        } else {
            let doneCount = selected.filter { $0.state == "completed" || $0.state == "matched" }.count
            effectiveCurrent = doneCount > 0 ? doneCount : job.currentTitle
        }

        return EngramJob(
            id: job.id,
            title: job.title,
            contentType: job.contentType,
            stage: job.stage,
            progressPercent: job.progressPercent,
            speed: job.speed,
            etaSeconds: job.etaSeconds,
            currentTitle: effectiveCurrent,
            totalTitles: effectiveTotal,
            currentEpisode: currentEpisode,
            remainingEpisodesCount: remainingCount,
            reviewReason: job.reviewReason,
            errorMessage: job.errorMessage,
            driveID: job.driveID,
            detailLine: job.detailLine,
            updatedAt: job.updatedAt
        )
    }

    private static func parseJobDict(_ dict: [String: Any], now: Date) -> EngramJob? {
        let rawID = nonEmptyString(dict["id"]) ?? UUID().uuidString
        let rawState = (dict["state"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "idle"
        let stage = classifyStage(rawState)

        let rawContentType = (dict["content_type"] as? String)?.lowercased() ?? "unknown"
        let contentType = EngramContentType(rawValue: rawContentType) ?? .unknown

        let baseTitle = firstNonEmpty(
            nonEmptyString(dict["tmdb_name"]),
            nonEmptyString(dict["detected_title"]),
            nonEmptyString(dict["volume_label"])
        ) ?? "Disc Job #\(rawID)"

        let season = parseInt(dict["detected_season"])
        let displayTitle: String
        if contentType == .tv, let season, season > 0, !baseTitle.lowercased().contains("season") && !baseTitle.lowercased().contains("s\(String(format: "%02d", season))") {
            displayTitle = "\(baseTitle) (S\(String(format: "%02d", season)))"
        } else {
            displayTitle = baseTitle
        }

        let rawProgress = parseDouble(dict["progress_percent"])
        let progress: Double?
        if let p = rawProgress {
            if stage == .completed {
                progress = 100.0
            } else if stage.isActive || p > 0 {
                progress = min(max(p, 0), 100)
            } else {
                progress = nil
            }
        } else {
            progress = stage == .completed ? 100.0 : nil
        }

        let rawSpeed = nonEmptyString(dict["current_speed"])
        let speed = (rawSpeed == "0.0x" || rawSpeed == "0x") ? nil : rawSpeed

        let rawETA = parseInt(dict["eta_seconds"])
        let etaSeconds = (rawETA ?? 0) > 0 ? rawETA : nil

        let currentTitle = parseInt(dict["current_title"])
        let totalTitles = parseInt(dict["total_titles"])

        let remainingFallback: Int?
        if let total = totalTitles, total > 0, let cur = currentTitle, cur > 0, stage.isActive {
            remainingFallback = max(0, total - cur)
        } else {
            remainingFallback = nil
        }

        let reviewReason = nonEmptyString(dict["review_reason"])
        let errorMessage = nonEmptyString(dict["error_message"])
        let driveID = nonEmptyString(dict["drive_id"])

        var detailParts: [String] = []
        if let driveID { detailParts.append(driveID) }
        if let total = totalTitles, total > 0, let cur = currentTitle, cur > 0 {
            detailParts.append("Title \(cur)/\(total)")
        }
        let detailLine = detailParts.isEmpty ? nil : detailParts.joined(separator: " · ")

        return EngramJob(
            id: rawID,
            title: displayTitle,
            contentType: contentType,
            stage: stage,
            progressPercent: progress,
            speed: speed,
            etaSeconds: etaSeconds,
            currentTitle: currentTitle,
            totalTitles: totalTitles,
            currentEpisode: nil,
            remainingEpisodesCount: remainingFallback,
            reviewReason: reviewReason,
            errorMessage: errorMessage,
            driveID: driveID,
            detailLine: detailLine,
            updatedAt: now
        )
    }

    // MARK: - Loguru Log Parsing (`SSH / Docker` & `Log File` modes)

    private static let ansiEscapeRegex = try? NSRegularExpression(pattern: #"\x1B\[[0-9;]*[A-Za-z]"#)
    private static let loguruLineRegex = try? NSRegularExpression(
        pattern: #"^\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}(?:\.\d+)?\s*\|\s*([A-Z]+)\s*\|\s*job=([^\s|]+)\s*\|\s*(?:[^-]+-\s*)?(.*)$"#
    )
    private static let episodeCodeRegex = try? NSRegularExpression(
        pattern: #"\b(S\d{1,2}E\d{1,2})\b"#,
        options: [.caseInsensitive]
    )
    private static let percentRegex = try? NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*%"#
    )
    private static let speedRegex = try? NSRegularExpression(
        pattern: #"\b(\d+(?:\.\d+)?x)\b"#,
        options: [.caseInsensitive]
    )
    private static let titleFractionRegex = try? NSRegularExpression(
        pattern: #"(?:title|track|episode)\s+(\d+)\s*(?:of|/)\s*(\d+)"#,
        options: [.caseInsensitive]
    )
    private static let quotedTitleRegex = try? NSRegularExpression(
        pattern: #"(?:detected_title|tmdb_name|identified(?:\s+disc)?|starting\s+rip\s+for|ripping|organizing)\s*[:=]\s*['"]?([^'"|\n,]+)['"]?"#,
        options: [.caseInsensitive]
    )
    private static let stateTransitionRegex = try? NSRegularExpression(
        pattern: #"(?:state\s*(?:->|→|changed\s+to|=)|transition(?:ing)?\s+to)\s*['"]?(idle|identifying|backing_up|review_needed|ripping|matching|organizing|completed|failed)['"]?"#,
        options: [.caseInsensitive]
    )

    /// Parses Engram's `loguru` log tail (from `docker logs` or `~/.engram/engram.log`).
    public static func parseLoguruContent(_ content: String, sourcePath: String, now: Date = Date()) -> [EngramJob] {
        let stripped = stripANSI(content)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let rawLines = stripped.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !rawLines.isEmpty else { return [] }

        struct JobAccumulator {
            let id: String
            var title: String?
            var contentType: EngramContentType = .unknown
            var stage: EngramJobStage = .idle
            var progress: Double?
            var speed: String?
            var currentTitle: Int?
            var totalTitles: Int?
            var currentEpisode: String?
            var matchedEpisodes: Set<String> = []
            var reviewReason: String?
            var errorMessage: String?
            var detailLine: String?
            var lastSeenOrder: Int = 0
        }

        var jobsByID: [String: JobAccumulator] = [:]
        var latestJobID: String?

        for (index, line) in rawLines.enumerated() {
            var jobID: String?
            var message = line
            var level = "INFO"

            if let match = loguruLineRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) {
                if let r = Range(match.range(at: 1), in: line) {
                    level = String(line[r]).trimmingCharacters(in: .whitespaces)
                }
                if let r = Range(match.range(at: 2), in: line) {
                    let rawJob = String(line[r]).trimmingCharacters(in: .whitespaces)
                    if rawJob != "-" && !rawJob.isEmpty {
                        jobID = rawJob
                    }
                }
                if let r = Range(match.range(at: 3), in: line) {
                    message = String(line[r]).trimmingCharacters(in: .whitespaces)
                }
            }

            guard let activeID = jobID ?? latestJobID else { continue }
            latestJobID = activeID
            var acc = jobsByID[activeID] ?? JobAccumulator(id: activeID)
            acc.lastSeenOrder = index
            let lower = message.lowercased()

            // Explicit state transitions
            if let match = stateTransitionRegex?.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
               let r = Range(match.range(at: 1), in: message) {
                acc.stage = classifyStage(String(message[r]))
                acc.detailLine = message
            } else if lower.contains("review_needed") || lower.contains("needs human review") || lower.contains("flagged for review") {
                acc.stage = .reviewNeeded
                acc.reviewReason = message
                acc.detailLine = message
            } else if lower.contains("job completed") || lower.contains("organization complete") || lower.contains("finished organizing") {
                acc.stage = .completed
                acc.progress = 100.0
                acc.detailLine = message
            } else if lower.contains("job failed") || (level == "ERROR" && lower.contains("failed")) {
                acc.stage = .failed
                acc.errorMessage = message
                acc.detailLine = message
            } else if lower.contains("backing up") || lower.contains("backing_up") {
                acc.stage = .backingUp
                acc.detailLine = message
            } else if lower.contains("organizing") || lower.contains("moving to library") {
                acc.stage = .organizing
                acc.detailLine = message
            } else if lower.contains("matching") || lower.contains("transcribing") || lower.contains("fingerprinting") {
                acc.stage = .matching
                acc.detailLine = message
            } else if lower.contains("ripping") || lower.contains("extracting title") {
                acc.stage = .ripping
                acc.detailLine = message
            } else if lower.contains("identifying") || lower.contains("scanning disc") {
                if acc.stage == .idle { acc.stage = .identifying }
                acc.detailLine = message
            }

            // Title detection
            if let match = quotedTitleRegex?.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
               let r = Range(match.range(at: 1), in: message) {
                let candidate = String(message[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty && candidate.count < 100 && !candidate.lowercased().hasPrefix("title ") {
                    acc.title = candidate
                }
            }

            // Episode detection (S01E03)
            if let match = episodeCodeRegex?.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
               let r = Range(match.range(at: 1), in: message) {
                let ep = String(message[r]).uppercased()
                acc.currentEpisode = ep
                acc.matchedEpisodes.insert(ep)
                acc.contentType = .tv
            }

            // Title fraction ("Title 2 of 6" / "Title 2/6")
            if let match = titleFractionRegex?.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
               let r1 = Range(match.range(at: 1), in: message),
               let r2 = Range(match.range(at: 2), in: message),
               let cur = Int(message[r1]),
               let tot = Int(message[r2]), tot > 0 {
                acc.currentTitle = cur
                acc.totalTitles = tot
            }

            // Progress percentage
            if let match = percentRegex?.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
               let r = Range(match.range(at: 1), in: message),
               let pct = Double(message[r]) {
                acc.progress = min(max(pct, 0), 100)
                if acc.stage == .idle { acc.stage = .ripping }
            }

            // Speed ("2.3x")
            if let match = speedRegex?.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
               let r = Range(match.range(at: 1), in: message) {
                let sp = String(message[r])
                if sp != "0.0x" && sp != "0x" {
                    acc.speed = sp
                }
            }

            jobsByID[activeID] = acc
        }

        // Return most recently active job(s), newest first
        let sorted = jobsByID.values
            .filter { $0.stage != .idle }
            .sorted { $0.lastSeenOrder > $1.lastSeenOrder }

        return sorted.map { acc in
            let remaining: Int?
            if let total = acc.totalTitles, total > 0, let cur = acc.currentTitle, cur > 0 {
                remaining = acc.stage == .completed ? 0 : max(0, total - cur)
            } else {
                remaining = nil
            }
            return EngramJob(
                id: acc.id,
                title: acc.title ?? "Engram Job #\(acc.id)",
                contentType: acc.contentType,
                stage: acc.stage,
                progressPercent: acc.progress,
                speed: acc.speed,
                etaSeconds: nil,
                currentTitle: acc.currentTitle,
                totalTitles: acc.totalTitles,
                currentEpisode: acc.currentEpisode,
                remainingEpisodesCount: remaining,
                reviewReason: acc.reviewReason,
                errorMessage: acc.errorMessage,
                driveID: nil,
                detailLine: acc.detailLine,
                updatedAt: now
            )
        }
    }

    // MARK: - Helpers

    public static func stripANSI(_ raw: String) -> String {
        guard let regex = ansiEscapeRegex else { return raw }
        let range = NSRange(raw.startIndex..., in: raw)
        return regex.stringByReplacingMatches(in: raw, options: [], range: range, withTemplate: "")
    }

    private static func classifyStage(_ raw: String) -> EngramJobStage {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = EngramJobStage(rawValue: lower) {
            return exact
        }
        if lower.contains("review") { return .reviewNeeded }
        if lower.contains("backup") || lower.contains("backing") { return .backingUp }
        if lower.contains("rip") { return .ripping }
        if lower.contains("match") { return .matching }
        if lower.contains("organiz") { return .organizing }
        if lower.contains("identif") || lower.contains("scan") { return .identifying }
        if lower.contains("complet") || lower.contains("done") || lower.contains("success") { return .completed }
        if lower.contains("fail") || lower.contains("error") { return .failed }
        return .idle
    }

    private static func nonEmptyString(_ raw: Any?) -> String? {
        guard let raw else { return nil }
        let str: String
        if let s = raw as? String {
            str = s
        } else if let n = raw as? NSNumber {
            str = n.stringValue
        } else {
            return nil
        }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for v in values {
            if let v, !v.isEmpty { return v }
        }
        return nil
    }

    private static func parseDouble(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private static func parseInt(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }
}
