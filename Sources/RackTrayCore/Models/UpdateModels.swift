import Foundation

/// Semantic version parsed from strings like `"1.5.0"`, `"v1.5.0"`, or `"1.5.0-beta.1"`.
public struct AppVersion: Sendable, Equatable, Hashable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public var description: String {
        let base = "\(major).\(minor).\(patch)"
        if let prerelease, !prerelease.isEmpty {
            return "\(base)-\(prerelease)"
        }
        return base
    }

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
        let cleaned = prerelease?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.prerelease = (cleaned?.isEmpty == false) ? cleaned : nil
    }

    public init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        // Strip optional build metadata (+...)
        if let plusIdx = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIdx])
        }

        let corePart: String
        let prePart: String?
        if let dashIdx = trimmed.firstIndex(of: "-") {
            corePart = String(trimmed[..<dashIdx])
            let afterDash = String(trimmed[trimmed.index(after: dashIdx)...])
            prePart = afterDash.isEmpty ? nil : afterDash
        } else {
            corePart = trimmed
            prePart = nil
        }

        let components = corePart.split(separator: ".")
        guard !components.isEmpty, components.count <= 3 else { return nil }
        guard let major = Int(components[0]), major >= 0 else { return nil }

        let minor: Int
        if components.count >= 2 {
            guard let m = Int(components[1]), m >= 0 else { return nil }
            minor = m
        } else {
            minor = 0
        }

        let patch: Int
        if components.count >= 3 {
            guard let p = Int(components[2]), p >= 0 else { return nil }
            patch = p
        } else {
            patch = 0
        }

        self.init(major: major, minor: minor, patch: patch, prerelease: prePart)
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (.some, nil):
            // Prerelease is lower precedence than the corresponding stable release
            return true
        case (nil, .some):
            return false
        case let (.some(lPre), .some(rPre)):
            return lPre.localizedStandardCompare(rPre) == .orderedAscending
        }
    }
}

public struct AppUpdateRelease: Sendable, Equatable {
    public let version: AppVersion
    public let tagName: String
    public let title: String
    public let releaseNotes: String
    public let htmlURL: URL
    public let dmgDownloadURL: URL
    public let dmgFileName: String
    public let dmgSizeBytes: Int64?
    public let sha256DownloadURL: URL?
    public let publishedAt: Date?

    public init(
        version: AppVersion,
        tagName: String,
        title: String,
        releaseNotes: String,
        htmlURL: URL,
        dmgDownloadURL: URL,
        dmgFileName: String,
        dmgSizeBytes: Int64? = nil,
        sha256DownloadURL: URL? = nil,
        publishedAt: Date? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.releaseNotes = releaseNotes
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.dmgFileName = dmgFileName
        self.dmgSizeBytes = dmgSizeBytes
        self.sha256DownloadURL = sha256DownloadURL
        self.publishedAt = publishedAt
    }
}

public enum AppUpdateState: Sendable, Equatable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case updateAvailable(AppUpdateRelease)
    case downloading(release: AppUpdateRelease, progress: Double?, status: String)
    case installing(release: AppUpdateRelease, status: String)
    case failed(message: String, release: AppUpdateRelease? = nil)

    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    public var availableRelease: AppUpdateRelease? {
        switch self {
        case .updateAvailable(let release):
            return release
        case .downloading(let release, _, _):
            return release
        case .installing(let release, _):
            return release
        case .failed(_, let release):
            return release
        default:
            return nil
        }
    }
}
