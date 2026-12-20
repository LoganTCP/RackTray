import Foundation

public enum ShortcutKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case web
    case smb

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .web: return "Web Link (HTTP/S)"
        case .smb: return "SMB Server"
        }
    }
}

public enum ShortcutIconKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case favicon
    case sfSymbol
    case customImage

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .favicon: return "Site Favicon"
        case .sfSymbol: return "Icon Pack"
        case .customImage: return "Custom Image"
        }
    }
}

/// A predefined share / directory mount point on an SMB Server shortcut's single host.
public struct ShortcutShareItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var sharePath: String

    public init(id: UUID = UUID(), name: String = "", sharePath: String) {
        self.id = id
        self.name = name
        self.sharePath = sharePath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        self.sharePath = (try? c.decodeIfPresent(String.self, forKey: .sharePath)) ?? ""
    }

    public var displayName: String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty { return trimmedName }
        let clean = normalizedRelativePath
        return clean.isEmpty ? "Share" : clean
    }

    /// Normalizes the share path relative to the parent SMB server (strips leading slashes).
    public var normalizedRelativePath: String {
        var clean = sharePath.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix("/") {
            clean.removeFirst()
        }
        return clean
    }
}

public struct AdditionalShortcut: Codable, Sendable, Equatable, Identifiable {
    public static let maxCount = 10

    public static let builtInSymbols: [(symbol: String, label: String)] = [
        ("globe", "Globe"),
        ("server.rack", "Server"),
        ("chevron.left.forwardslash.chevron.right", "Code"),
        ("film", "Media"),
        ("play.tv.fill", "TV"),
        ("music.note", "Music"),
        ("opticaldisc", "Disc"),
        ("externaldrive.fill", "Storage"),
        ("externaldrive.connected.to.line.below", "Network Share"),
        ("folder.fill", "Folder"),
        ("terminal.fill", "Terminal"),
        ("network", "Network"),
        ("shield.fill", "Security"),
        ("lock.shield.fill", "Vault"),
        ("cpu", "Compute"),
        ("chart.bar.fill", "Metrics"),
        ("wrench.and.screwdriver.fill", "Tools"),
        ("house.fill", "Home"),
        ("cloud.fill", "Cloud"),
        ("bolt.fill", "Power"),
        ("doc.text.fill", "Docs"),
        ("tray.full.fill", "Queue"),
        ("gearshape.fill", "Config"),
        ("star.fill", "Favorite"),
        ("link", "Link")
    ]

    public var id: UUID
    public var kind: ShortcutKind
    public var title: String
    public var urlString: String
    public var iconKind: ShortcutIconKind
    public var symbolName: String
    public var customImagePath: String
    /// Predefined shares / mount points on this SMB server (only used when `kind == .smb`).
    public var smbShares: [ShortcutShareItem]

    public init(
        id: UUID = UUID(),
        kind: ShortcutKind? = nil,
        title: String,
        urlString: String,
        iconKind: ShortcutIconKind = .favicon,
        symbolName: String = "globe",
        customImagePath: String = "",
        smbShares: [ShortcutShareItem] = []
    ) {
        self.id = id
        if let kind {
            self.kind = kind
        } else {
            let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            self.kind = trimmed.hasPrefix("smb://") ? .smb : .web
        }
        self.title = title
        self.urlString = urlString
        self.iconKind = iconKind
        self.symbolName = symbolName
        self.customImagePath = customImagePath
        self.smbShares = smbShares
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        let decodedURL = (try? c.decodeIfPresent(String.self, forKey: .urlString)) ?? ""
        if let decodedKind = try? c.decodeIfPresent(ShortcutKind.self, forKey: .kind) {
            self.kind = decodedKind
        } else {
            let lower = decodedURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            self.kind = lower.hasPrefix("smb://") ? .smb : .web
        }
        self.title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        self.urlString = decodedURL
        self.iconKind = (try? c.decodeIfPresent(ShortcutIconKind.self, forKey: .iconKind)) ?? .favicon
        self.symbolName = (try? c.decodeIfPresent(String.self, forKey: .symbolName)) ?? "globe"
        self.customImagePath = (try? c.decodeIfPresent(String.self, forKey: .customImagePath)) ?? ""
        self.smbShares = (try? c.decodeIfPresent([ShortcutShareItem].self, forKey: .smbShares)) ?? []
    }

    public var isSMBShortcut: Bool {
        kind == .smb || urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("smb://")
    }

    public var resolvedURL: URL? {
        Self.resolveURL(urlString, defaultScheme: isSMBShortcut ? "smb" : "https")
    }

    /// Resolves a single SMB share URL anchored strictly to this shortcut's server host.
    public func resolvedSMBURL(forSharePath sharePath: String) -> URL? {
        guard isSMBShortcut, let baseURL = resolvedURL, let host = baseURL.host, !host.isEmpty else {
            return nil
        }
        var comps = URLComponents()
        comps.scheme = "smb"
        comps.user = baseURL.user
        comps.host = host
        comps.port = baseURL.port

        let cleanShare = sharePath.trimmingCharacters(in: .whitespacesAndNewlines)
        var relative = cleanShare
        while relative.hasPrefix("/") {
            relative.removeFirst()
        }
        if !relative.isEmpty {
            let unescaped = relative.removingPercentEncoding ?? relative
            comps.path = "/\(unescaped)"
        }
        return comps.url
    }

    /// Resolved predefined shares for this SMB server shortcut.
    public var resolvedSMBShares: [(item: ShortcutShareItem, url: URL)] {
        guard isSMBShortcut else { return [] }
        return smbShares.compactMap { item in
            let rel = item.normalizedRelativePath
            guard !rel.isEmpty, let url = resolvedSMBURL(forSharePath: rel) else { return nil }
            return (item, url)
        }
    }

    /// Direct mount URL when the SMB shortcut has 0 or 1 share configured (no dropdown needed).
    public var primaryActionURL: URL? {
        if isSMBShortcut {
            let shares = resolvedSMBShares
            if shares.count == 1 {
                return shares[0].url
            }
        }
        return resolvedURL
    }

    public var hasShareDropdown: Bool {
        isSMBShortcut && resolvedSMBShares.count >= 2
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return resolvedURL?.host ?? urlString
    }

    /// Safely resolves an HTTP(S) or SMB URL, percent-encoding spaces and special characters
    /// without double-encoding existing `%20` sequences.
    public static func resolveURL(_ raw: String, defaultScheme: String = "https") -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "\(defaultScheme)://\(trimmed)"

        if normalized.lowercased().hasPrefix("smb://") {
            let decoded = normalized.removingPercentEncoding ?? normalized
            if let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
               let url = URL(string: encoded),
               let host = url.host, !host.isEmpty {
                return url
            }
            return nil
        }

        if let direct = URL(string: normalized) {
            return direct
        }
        let decoded = normalized.removingPercentEncoding ?? normalized
        if let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
            return URL(string: encoded)
        }
        return nil
    }

    public static func defaultGitHubShortcut() -> AdditionalShortcut {
        AdditionalShortcut(
            kind: .web,
            title: "RackTray",
            urlString: "https://github.com/LoganTCP/RackTray",
            iconKind: .favicon,
            symbolName: "chevron.left.forwardslash.chevron.right",
            customImagePath: ""
        )
    }
}
