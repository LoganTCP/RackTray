import Foundation

public enum AppThemePreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case tahoeSunset = "tahoe_sunset"
    case oceanic = "oceanic"
    case emerald = "emerald"
    case amber = "amber"
    case graphite = "graphite"
    case system = "system"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tahoeSunset: return "Tahoe Sunset"
        case .oceanic: return "Oceanic"
        case .emerald: return "Emerald"
        case .amber: return "Amber"
        case .graphite: return "Graphite"
        case .system: return "System Accent"
        case .custom: return "Custom"
        }
    }

    public var defaultPrimaryHex: String {
        switch self {
        case .tahoeSunset: return "#FA7A24"
        case .oceanic: return "#14B8D4"
        case .emerald: return "#10B981"
        case .amber: return "#F59E0B"
        case .graphite: return "#94A3B8"
        case .system: return "#0A84FF"
        case .custom: return "#FA7A24"
        }
    }

    public var defaultSecondaryHex: String {
        switch self {
        case .tahoeSunset: return "#4F45D9"
        case .oceanic: return "#2563EB"
        case .emerald: return "#0D9488"
        case .amber: return "#EA580C"
        case .graphite: return "#64748B"
        case .system: return "#5E5CE6"
        case .custom: return "#4F45D9"
        }
    }
}

public enum AppAppearanceMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum MenuBarIconOption: String, Codable, Sendable, CaseIterable, Identifiable {
    case serverRack = "server.rack"
    case xserve = "xserve"
    case cpu = "cpu"
    case storage = "externaldrive.connected.to.line.below"
    case cluster = "point.3.connected.trianglepath.dotted"
    case containers = "square.stack.3d.up"
    case gauge = "gauge.with.dots.needle.67percent"
    case terminal = "terminal"
    case opticalDisc = "opticaldisc"

    public var id: String { rawValue }

    public var symbolName: String { rawValue }

    public var displayName: String {
        switch self {
        case .serverRack: return "Server Rack"
        case .xserve: return "Blade"
        case .cpu: return "CPU"
        case .storage: return "NAS"
        case .cluster: return "Cluster"
        case .containers: return "Stacks"
        case .gauge: return "Gauge"
        case .terminal: return "Terminal"
        case .opticalDisc: return "Disc"
        }
    }
}

/// Customizable hex color scheme persisted in `~/Library/Application Support/RackTray/config.json`.
/// Basic primary & secondary colors are exposed in Settings UI; optional per-element overrides
/// can be edited directly in `config.json` for fine-grained theming without cluttering Settings.
public struct CustomThemeConfig: Codable, Sendable, Equatable {
    public var primaryHex: String
    public var secondaryHex: String

    // Optional power-user per-module / per-element overrides (edit directly in config.json)
    public var proxmoxAccentHex: String?
    public var cpuRingHex: String?
    public var ramRingHex: String?
    public var armAccentHex: String?
    public var engramAccentHex: String?
    public var handBrakeAccentHex: String?
    public var backupAccentHex: String?
    public var cardTintHex: String?

    public init(
        primaryHex: String = "#FA7A24",
        secondaryHex: String = "#4F45D9",
        proxmoxAccentHex: String? = nil,
        cpuRingHex: String? = nil,
        ramRingHex: String? = nil,
        armAccentHex: String? = nil,
        engramAccentHex: String? = nil,
        handBrakeAccentHex: String? = nil,
        backupAccentHex: String? = nil,
        cardTintHex: String? = nil
    ) {
        self.primaryHex = primaryHex
        self.secondaryHex = secondaryHex
        self.proxmoxAccentHex = proxmoxAccentHex
        self.cpuRingHex = cpuRingHex
        self.ramRingHex = ramRingHex
        self.armAccentHex = armAccentHex
        self.engramAccentHex = engramAccentHex
        self.handBrakeAccentHex = handBrakeAccentHex
        self.backupAccentHex = backupAccentHex
        self.cardTintHex = cardTintHex
    }

    /// Parses `#RRGGBB` or `RRGGBB` (and optional `#RRGGBBAA`) into normalized sRGB components.
    public static func parseHex(_ raw: String?) -> (r: Double, g: Double, b: Double, a: Double)? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6 || cleaned.count == 8,
              let value = UInt64(cleaned, radix: 16) else {
            return nil
        }

        if cleaned.count == 6 {
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            return (r, g, b, 1.0)
        } else {
            let r = Double((value >> 24) & 0xFF) / 255.0
            let g = Double((value >> 16) & 0xFF) / 255.0
            let b = Double((value >> 8) & 0xFF) / 255.0
            let a = Double(value & 0xFF) / 255.0
            return (r, g, b, a)
        }
    }

    public static func formatHex(r: Double, g: Double, b: Double) -> String {
        let ri = Int(min(max(r, 0), 1) * 255.0 + 0.5)
        let gi = Int(min(max(g, 0), 1) * 255.0 + 0.5)
        let bi = Int(min(max(b, 0), 1) * 255.0 + 0.5)
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}
