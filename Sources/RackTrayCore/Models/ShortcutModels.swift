import Foundation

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
    public var title: String
    public var urlString: String
    public var iconKind: ShortcutIconKind
    public var symbolName: String
    public var customImagePath: String

    public init(
        id: UUID = UUID(),
        title: String,
        urlString: String,
        iconKind: ShortcutIconKind = .favicon,
        symbolName: String = "globe",
        customImagePath: String = ""
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.iconKind = iconKind
        self.symbolName = symbolName
        self.customImagePath = customImagePath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        self.urlString = (try? c.decodeIfPresent(String.self, forKey: .urlString)) ?? ""
        self.iconKind = (try? c.decodeIfPresent(ShortcutIconKind.self, forKey: .iconKind)) ?? .favicon
        self.symbolName = (try? c.decodeIfPresent(String.self, forKey: .symbolName)) ?? "globe"
        self.customImagePath = (try? c.decodeIfPresent(String.self, forKey: .customImagePath)) ?? ""
    }

    public var resolvedURL: URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("://") {
            return URL(string: trimmed)
        }
        return URL(string: "https://\(trimmed)")
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return resolvedURL?.host ?? urlString
    }

    public static func defaultGitHubShortcut() -> AdditionalShortcut {
        AdditionalShortcut(
            title: "RackTray",
            urlString: "https://github.com/LoganTCP/RackTray",
            iconKind: .favicon,
            symbolName: "chevron.left.forwardslash.chevron.right",
            customImagePath: ""
        )
    }
}
