import Foundation

public enum RipperParser {
    // MARK: - ARM / Generic JSON Endpoint Parsing

    /// Parses JSON returned by Automatic Ripping Machine (e.g. `/json?mode=joblist`) or compatible status endpoints.
    public static func parseARMJSON(_ data: Data, now: Date = Date()) throws -> [RipJob] {
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        var jobDicts: [[String: Any]] = []

        if let array = jsonObject as? [[String: Any]] {
            jobDicts = array
        } else if let root = jsonObject as? [String: Any] {
            if let resultsArray = root["results"] as? [[String: Any]] {
                jobDicts = resultsArray
            } else if let resultsMap = root["results"] as? [String: Any] {
                for key in resultsMap.keys.sorted() {
                    if let jobObj = resultsMap[key] as? [String: Any] {
                        var copy = jobObj
                        if copy["job_id"] == nil && copy["id"] == nil {
                            copy["job_id"] = key
                        }
                        jobDicts.append(copy)
                    }
                }
            } else if let jobsArray = root["jobs"] as? [[String: Any]] {
                jobDicts = jobsArray
            } else if root["title"] != nil || root["status"] != nil || root["stage"] != nil || root["progress"] != nil {
                jobDicts = [root]
            }
        }

        return jobDicts.compactMap { parseARMJobDict($0, now: now) }
    }

    private static func parseARMJobDict(_ dict: [String: Any], now: Date) -> RipJob? {
        let rawID = stringValue(dict["job_id"])
            ?? stringValue(dict["id"])
            ?? stringValue(dict["crc_id"])
            ?? stringValue(dict["devpath"])
            ?? UUID().uuidString

        let title = firstNonEmpty(
            stringValue(dict["title"]),
            stringValue(dict["title_auto"]),
            stringValue(dict["label"]),
            stringValue(dict["name"]),
            stringValue(dict["devpath"])
        ) ?? "Disc Job #\(rawID)"

        let discType = firstNonEmpty(
            stringValue(dict["disctype"]),
            stringValue(dict["video_type"]),
            stringValue(dict["media_type"])
        )?.uppercased()

        let rawStatus = stringValue(dict["status"]) ?? ""
        let rawStage = stringValue(dict["stage"]) ?? ""
        let combinedStageText = "\(rawStatus) \(rawStage)".trimmingCharacters(in: .whitespacesAndNewlines)

        let progress = parseNumericPercent(
            dict["progress"] ?? dict["progress_round"] ?? dict["percent"] ?? dict["percentage"]
        )
        let fps = parseDouble(dict["fps"])
        let eta = firstNonEmpty(stringValue(dict["eta"]), stringValue(dict["time_remaining"]))

        let stage = classifyStage(status: rawStatus, stageText: rawStage, progress: progress)

        let detailLine: String?
        if !rawStage.isEmpty && rawStage.lowercased() != rawStatus.lowercased() {
            detailLine = rawStage
        } else if !combinedStageText.isEmpty {
            detailLine = combinedStageText
        } else {
            detailLine = nil
        }

        let logfile = stringValue(dict["logfile"])

        return RipJob(
            id: rawID,
            title: title,
            discType: discType,
            stage: stage,
            progressPercent: progress,
            fps: fps,
            eta: eta,
            detailLine: detailLine,
            logfile: logfile,
            updatedAt: now
        )
    }

    // MARK: - HandBrake / ARM Log File Parsing

    /// Parses tail text from a HandBrakeCLI or Automatic Ripping Machine log file.
    public static func parseLogContent(_ content: String, sourcePath: String, now: Date = Date()) -> [RipJob] {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return [] }

        let fallbackTitle = URL(fileURLWithPath: sourcePath).deletingPathExtension().lastPathComponent
        var detectedTitle: String?
        var detectedDiscType: String?
        var latestProgress: Double?
        var latestFPS: Double?
        var latestETA: String?
        var latestDetail: String?
        var stage: RipStage = .idle

        // Matches standard HandBrakeCLI (`Encoding: task 1 of 1, 64.25 % (...)`),
        // jlesage/docker-handbrake (`[autovideoconverter] Encoding /watch/Movie.mkv: task 1 of 1, 61.42 % (...)`,
        // including filenames containing colons), and bare `task 1 of 1, 61.42 % (...)` lines.
        let handbrakeRegex = try? NSRegularExpression(
            pattern: #"(?:Encoding(?:\s+(.+?))?:\s*(?:Encoding:\s*)?)?task\s+\d+\s+of\s+\d+,\s*(\d+(?:\.\d+)?)\s*%(?:\s*\((?:(\d+(?:\.\d+)?)\s*fps)?(?:.*?ETA\s+([0-9hms:]+))?\))?"#,
            options: [.caseInsensitive]
        )
        let titleRegex = try? NSRegularExpression(
            pattern: #"(?:Disc\s+title|ARM\s+title|Movie\s+title|Ripping\s+title|Title):\s*(.+)$"#,
            options: [.caseInsensitive]
        )
        let outputFileRegex = try? NSRegularExpression(
            pattern: #"(?:muxing:\s*Opening|Output\s+#0.*to\s+'|Encoding\s+file:)\s*([^\']+)"#,
            options: [.caseInsensitive]
        )
        let jlesageStartRegex = try? NSRegularExpression(
            pattern: #"Starting\s+conversion\s+of\s+'([^']+)'"#,
            options: [.caseInsensitive]
        )
        let genericPercentRegex = try? NSRegularExpression(
            pattern: #"(\d+(?:\.\d+)?)\s*%"#
        )

        for line in lines {
            let lower = line.lowercased()

            // Docker jlesage/handbrake: starting a new conversion resets any prior finished/failed job in the log tail
            if let match = jlesageStartRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range(at: 1), in: line) {
                let filePath = String(line[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                let base = URL(fileURLWithPath: filePath).deletingPathExtension().lastPathComponent
                if !base.isEmpty {
                    detectedTitle = base
                }
                stage = .transcoding
                latestProgress = 0
                latestFPS = nil
                latestETA = nil
                latestDetail = line
                continue
            }

            if lower.contains("bluray") || lower.contains("blu-ray") || lower.contains("bdmv") {
                detectedDiscType = "BLU-RAY"
            } else if lower.contains("dvd") {
                detectedDiscType = detectedDiscType ?? "DVD"
            } else if lower.contains("music") || lower.contains("audio cd") {
                detectedDiscType = detectedDiscType ?? "CD"
            }

            if let match = titleRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range(at: 1), in: line) {
                let candidate = String(line[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    detectedTitle = candidate
                }
            } else if detectedTitle == nil,
                      let match = outputFileRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let range = Range(match.range(at: 1), in: line) {
                let filePath = String(line[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                let base = URL(fileURLWithPath: filePath).deletingPathExtension().lastPathComponent
                if !base.isEmpty {
                    detectedTitle = base
                }
            }

            // HandBrake encoding progress line (HandBrakeCLI & jlesage/docker-handbrake autovideoconverter)
            if let match = handbrakeRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let pctRange = Range(match.range(at: 2), in: line),
               let pct = Double(line[pctRange]) {
                if match.range(at: 1).location != NSNotFound,
                   let videoRange = Range(match.range(at: 1), in: line) {
                    let videoPath = String(line[videoRange])
                        .trimmingCharacters(in: CharacterSet(charactersIn: "'\" ").union(.whitespacesAndNewlines))
                    let base = URL(fileURLWithPath: videoPath).deletingPathExtension().lastPathComponent
                    if !base.isEmpty {
                        detectedTitle = base
                    }
                }
                stage = .transcoding
                latestProgress = min(max(pct, 0), 100)
                if match.range(at: 3).location != NSNotFound,
                   let fpsRange = Range(match.range(at: 3), in: line) {
                    latestFPS = Double(line[fpsRange])
                }
                if match.range(at: 4).location != NSNotFound,
                   let etaRange = Range(match.range(at: 4), in: line) {
                    latestETA = String(line[etaRange])
                }
                latestDetail = line
                continue
            }

            // MakeMKV PRGV:current,total,max
            if line.hasPrefix("PRGV:") {
                let parts = line.dropFirst(5).split(separator: ",").compactMap { Double($0) }
                if parts.count >= 3, parts[2] > 0 {
                    stage = .ripping
                    latestProgress = min(max((parts[1] / parts[2]) * 100.0, 0), 100)
                    latestDetail = "MakeMKV Ripping"
                    continue
                }
            }

            if lower.contains("ripping") && !lower.contains("complete") && !lower.contains("finished") {
                stage = .ripping
                latestDetail = line
                if let match = genericPercentRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let r = Range(match.range(at: 1), in: line),
                   let pct = Double(line[r]) {
                    latestProgress = min(max(pct, 0), 100)
                }
            } else if lower.contains("identifying") || lower.contains("scanning title") {
                if stage == .idle {
                    stage = .identifying
                }
                latestDetail = line
            }

            // Completion / Failure markers override previous active progress
            if lower.contains("encode done!") ||
                lower.contains("conversion ended successfully") ||
                lower.contains("conversion succeeded") ||
                lower.contains("ripping complete") ||
                lower.contains("arm processing complete") ||
                lower.contains("job completed") ||
                lower.contains("transcoding complete") {
                stage = .completed
                latestProgress = 100.0
                latestETA = "00:00"
                latestDetail = line
            } else if lower.contains("conversion failed") ||
                        lower.contains("rip failed") ||
                        lower.contains("encode failed") ||
                        lower.contains("fatal error") {
                stage = .failed
                latestDetail = line
            }
        }

        // Check for abcde Audio CD ripping/encoding/tagging progress
        if let abcdeJob = parseABCDELog(content, sourcePath: sourcePath, now: now) {
            return [abcdeJob]
        }

        if stage == .idle && latestProgress == nil {
            return []
        }

        let title = detectedTitle ?? (fallbackTitle.isEmpty ? "HandBrake / ARM Job" : fallbackTitle)
        let jobID = "log:\(sourcePath):\(title.lowercased())"

        return [
            RipJob(
                id: jobID,
                title: title,
                discType: detectedDiscType,
                stage: stage,
                progressPercent: latestProgress,
                fps: latestFPS,
                eta: latestETA,
                detailLine: latestDetail,
                updatedAt: now
            )
        ]
    }

    /// Parses `abcde` Audio CD ripping, encoding, and tagging output from an ARM or standalone log.
    public static func parseABCDELog(_ content: String, sourcePath: String, now: Date = Date()) -> RipJob? {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return nil }

        let tracksHeaderRegex = try? NSRegularExpression(pattern: #"Grabbing entire CD - tracks:\s*([0-9\s]+)"#, options: [.caseInsensitive])
        let selectedRegex = try? NSRegularExpression(pattern: #"Selected:\s*#\d+\s*\((.+?)\)"#, options: [.caseInsensitive])
        let grabbingRegex = try? NSRegularExpression(pattern: #"Grabbing track\s+(\d+):\s*(.+?)(?:\.\.\.)?$"#, options: [.caseInsensitive])
        let encodingRegex = try? NSRegularExpression(pattern: #"Encoding track\s+(\d+)\s+of\s+(\d+):\s*(.*?)(?:\.\.\.)?$"#, options: [.caseInsensitive])
        let taggingRegex = try? NSRegularExpression(pattern: #"Tagging track\s+(\d+)\s+of\s+(\d+):\s*(.*?)(?:\.\.\.)?$"#, options: [.caseInsensitive])

        var totalTracks: Int?
        var albumTitle: String?
        var currentTrackNum: Int?
        var currentTrackTitle: String?
        var maxGrabbedTrack = 0
        var maxEncodedTrack = 0
        var maxTaggedTrack = 0
        var stage: RipStage = .idle
        var sawABCDEMarker = false

        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            let lower = line.lowercased()

            if let match = tracksHeaderRegex?.firstMatch(in: line, range: range),
               let r = Range(match.range(at: 1), in: line) {
                let tracks = String(line[r]).split(whereSeparator: { $0.isWhitespace })
                if !tracks.isEmpty {
                    totalTracks = tracks.count
                    sawABCDEMarker = true
                    if stage == .idle { stage = .identifying }
                }
                continue
            }

            if let match = selectedRegex?.firstMatch(in: line, range: range),
               let r = Range(match.range(at: 1), in: line) {
                let candidate = String(line[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    albumTitle = candidate
                    sawABCDEMarker = true
                }
                continue
            }

            if let match = grabbingRegex?.firstMatch(in: line, range: range),
               let numRange = Range(match.range(at: 1), in: line),
               let trackNum = Int(line[numRange]) {
                sawABCDEMarker = true
                stage = .ripping
                currentTrackNum = trackNum
                maxGrabbedTrack = max(maxGrabbedTrack, trackNum)
                if let titleRange = Range(match.range(at: 2), in: line) {
                    let t = String(line[titleRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { currentTrackTitle = t }
                }
                continue
            }

            if let match = encodingRegex?.firstMatch(in: line, range: range),
               let numRange = Range(match.range(at: 1), in: line),
               let totalRange = Range(match.range(at: 2), in: line),
               let trackNum = Int(line[numRange]),
               let total = Int(line[totalRange]) {
                sawABCDEMarker = true
                stage = .encoding
                currentTrackNum = trackNum
                totalTracks = max(totalTracks ?? 0, total)
                maxEncodedTrack = max(maxEncodedTrack, trackNum)
                if let titleRange = Range(match.range(at: 3), in: line) {
                    let t = String(line[titleRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { currentTrackTitle = t }
                }
                continue
            }

            if let match = taggingRegex?.firstMatch(in: line, range: range),
               let numRange = Range(match.range(at: 1), in: line),
               let totalRange = Range(match.range(at: 2), in: line),
               let trackNum = Int(line[numRange]),
               let total = Int(line[totalRange]) {
                sawABCDEMarker = true
                stage = .tagging
                currentTrackNum = trackNum
                totalTracks = max(totalTracks ?? 0, total)
                maxTaggedTrack = max(maxTaggedTrack, trackNum)
                if let titleRange = Range(match.range(at: 3), in: line) {
                    let t = String(line[titleRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { currentTrackTitle = t }
                }
                continue
            }

            if sawABCDEMarker && (lower == "finished." || lower.hasSuffix("finished.") || lower.contains("arm processing complete")) {
                stage = .completed
            } else if sawABCDEMarker && (lower.contains("fatal error") || lower.contains("rip failed")) {
                stage = .failed
            }
        }

        guard sawABCDEMarker, stage != .idle else { return nil }

        let progressPercent: Double?
        if stage == .completed {
            progressPercent = 100.0
        } else if let total = totalTracks, total > 0 {
            let denom = Double(total)
            let grabRatio = min(Double(maxGrabbedTrack) / denom, 1.0)
            let encodeRatio = min(Double(maxEncodedTrack) / denom, 1.0)
            let tagRatio = min(Double(maxTaggedTrack) / denom, 1.0)
            let weighted = (grabRatio * 60.0) + (encodeRatio * 30.0) + (tagRatio * 10.0)
            progressPercent = min(max(weighted, 0.0), 99.0)
        } else {
            progressPercent = nil
        }

        var detailParts: [String] = []
        if let trackNum = currentTrackNum {
            if let total = totalTracks, total > 0 {
                detailParts.append("Track \(trackNum)/\(total)")
            } else {
                detailParts.append("Track \(trackNum)")
            }
        } else if let total = totalTracks, total > 0 {
            detailParts.append("\(total) tracks")
        }
        if let trackTitle = currentTrackTitle, !trackTitle.isEmpty {
            detailParts.append(trackTitle)
        }

        let fallbackTitle = URL(fileURLWithPath: sourcePath).deletingPathExtension().lastPathComponent
        let title = albumTitle ?? (fallbackTitle.isEmpty ? "Audio CD" : fallbackTitle)

        return RipJob(
            id: "abcde:\(sourcePath):\(title.lowercased())",
            title: title,
            discType: "CD",
            stage: stage,
            progressPercent: progressPercent,
            fps: nil,
            eta: nil,
            detailLine: detailParts.isEmpty ? nil : detailParts.joined(separator: " · "),
            updatedAt: now
        )
    }

    // MARK: - Helpers

    private static func classifyStage(status: String, stageText: String, progress: Double?) -> RipStage {
        let combined = "\(status) \(stageText)".lowercased()
        if combined.contains("fail") || combined.contains("error") {
            return .failed
        }
        if combined.contains("success") || combined.contains("complete") || combined.contains("finish") || combined.contains("done") {
            return .completed
        }
        if combined.contains("transcod") || combined.contains("handbrake") || combined.contains("encod") {
            return .transcoding
        }
        if combined.contains("rip") || combined.contains("makemkv") || combined.contains("copy") {
            return .ripping
        }
        if combined.contains("identif") || combined.contains("info") || combined.contains("scan") {
            return .identifying
        }
        if combined.contains("wait") || combined.contains("queue") {
            return .waiting
        }
        if combined.contains("active") || combined.contains("running") {
            return .ripping
        }
        if let progress, progress > 0 && progress < 100 {
            return .ripping
        }
        if let progress, progress >= 100 {
            return .completed
        }
        return .idle
    }

    private static func stringValue(_ raw: Any?) -> String? {
        if let s = raw as? String {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let n = raw as? NSNumber {
            return n.stringValue
        }
        return nil
    }

    private static func parseDouble(_ raw: Any?) -> Double? {
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String {
            let cleaned = s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(cleaned)
        }
        return nil
    }

    private static func parseNumericPercent(_ raw: Any?) -> Double? {
        guard let value = parseDouble(raw) else { return nil }
        return min(max(value, 0.0), 100.0)
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for value in values {
            if let value, !value.isEmpty { return value }
        }
        return nil
    }
}
