import AppKit
import RackTrayCore
import SwiftUI

public struct RackTrayPalette: Sendable {
    public let primary: Color
    public let secondary: Color
    public let proxmoxAccent: Color
    public let cpuRing: Color
    public let ramRing: Color
    public let armAccent: Color
    public let engramAccent: Color
    public let handBrakeAccent: Color
    public let backupAccent: Color
    public let cardTint: Color?

    public static func resolve(from settings: AppSettings) -> RackTrayPalette {
        let custom = settings.customTheme

        switch settings.themePreset {
        case .tahoeSunset:
            return RackTrayPalette(
                primary: Color(hex: "#FA7A24") ?? .orange,
                secondary: Color(hex: "#4F45D9") ?? .indigo,
                proxmoxAccent: Color(hex: "#FA7A24") ?? .orange,
                cpuRing: .cyan,
                ramRing: .blue,
                armAccent: .cyan,
                engramAccent: Color(hex: "#8B5CF6") ?? .purple,
                handBrakeAccent: Color(hex: "#5B52E8") ?? .indigo,
                backupAccent: .teal,
                cardTint: nil
            )

        case .oceanic:
            return RackTrayPalette(
                primary: Color(hex: "#14B8D4") ?? .cyan,
                secondary: Color(hex: "#2563EB") ?? .blue,
                proxmoxAccent: Color(hex: "#0EA5E9") ?? .cyan,
                cpuRing: Color(hex: "#22D3EE") ?? .cyan,
                ramRing: Color(hex: "#3B82F6") ?? .blue,
                armAccent: Color(hex: "#38BDF8") ?? .cyan,
                engramAccent: Color(hex: "#6366F1") ?? .indigo,
                handBrakeAccent: Color(hex: "#2563EB") ?? .blue,
                backupAccent: Color(hex: "#06B6D4") ?? .teal,
                cardTint: Color(hex: "#0EA5E9")?.opacity(0.05)
            )

        case .emerald:
            return RackTrayPalette(
                primary: Color(hex: "#10B981") ?? .green,
                secondary: Color(hex: "#0D9488") ?? .teal,
                proxmoxAccent: Color(hex: "#10B981") ?? .green,
                cpuRing: Color(hex: "#34D399") ?? .green,
                ramRing: Color(hex: "#14B8A6") ?? .teal,
                armAccent: Color(hex: "#2DD4BF") ?? .teal,
                engramAccent: Color(hex: "#34D399") ?? .mint,
                handBrakeAccent: Color(hex: "#059669") ?? .green,
                backupAccent: Color(hex: "#10B981") ?? .mint,
                cardTint: Color(hex: "#10B981")?.opacity(0.045)
            )

        case .amber:
            return RackTrayPalette(
                primary: Color(hex: "#F59E0B") ?? .orange,
                secondary: Color(hex: "#EA580C") ?? .orange,
                proxmoxAccent: Color(hex: "#F59E0B") ?? .orange,
                cpuRing: Color(hex: "#FBBF24") ?? .yellow,
                ramRing: Color(hex: "#F97316") ?? .orange,
                armAccent: Color(hex: "#F59E0B") ?? .orange,
                engramAccent: Color(hex: "#FB923C") ?? .orange,
                handBrakeAccent: Color(hex: "#EA580C") ?? .orange,
                backupAccent: Color(hex: "#D97706") ?? .orange,
                cardTint: Color(hex: "#F59E0B")?.opacity(0.045)
            )

        case .graphite:
            return RackTrayPalette(
                primary: Color(hex: "#94A3B8") ?? .gray,
                secondary: Color(hex: "#64748B") ?? .secondary,
                proxmoxAccent: Color(hex: "#94A3B8") ?? .gray,
                cpuRing: Color(hex: "#CBD5E1") ?? .gray,
                ramRing: Color(hex: "#94A3B8") ?? .gray,
                armAccent: Color(hex: "#94A3B8") ?? .gray,
                engramAccent: Color(hex: "#A1A1AA") ?? .gray,
                handBrakeAccent: Color(hex: "#64748B") ?? .gray,
                backupAccent: Color(hex: "#94A3B8") ?? .gray,
                cardTint: nil
            )

        case .system:
            // Resolve NSColor.controlAccentColor into a concrete sRGB Color so `.gradient` and
            // non-activating borderless NSPanels (Desktop Widget) never crash on unresolved dynamic colors.
            let resolved = NSColor.controlAccentColor.usingColorSpace(.sRGB)
                ?? NSColor(calibratedRed: 0.04, green: 0.52, blue: 1.0, alpha: 1.0)
            let r = Double(resolved.redComponent)
            let g = Double(resolved.greenComponent)
            let b = Double(resolved.blueComponent)
            let primary = Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
            let secondary = Color(
                .sRGB,
                red: max(0.0, r * 0.78),
                green: max(0.0, g * 0.78),
                blue: min(1.0, b * 1.06),
                opacity: 1.0
            )
            return RackTrayPalette(
                primary: primary,
                secondary: secondary,
                proxmoxAccent: primary,
                cpuRing: primary,
                ramRing: secondary,
                armAccent: primary,
                engramAccent: secondary,
                handBrakeAccent: secondary,
                backupAccent: primary,
                cardTint: nil
            )

        case .custom:
            let primary = Color(hex: custom.primaryHex) ?? .orange
            let secondary = Color(hex: custom.secondaryHex) ?? .indigo
            return RackTrayPalette(
                primary: primary,
                secondary: secondary,
                proxmoxAccent: Color(hex: custom.proxmoxAccentHex) ?? primary,
                cpuRing: Color(hex: custom.cpuRingHex) ?? primary,
                ramRing: Color(hex: custom.ramRingHex) ?? secondary,
                armAccent: Color(hex: custom.armAccentHex) ?? primary,
                engramAccent: Color(hex: custom.engramAccentHex) ?? secondary,
                handBrakeAccent: Color(hex: custom.handBrakeAccentHex) ?? secondary,
                backupAccent: Color(hex: custom.backupAccentHex) ?? primary,
                cardTint: Color(hex: custom.cardTintHex)?.opacity(0.08)
            )
        }
    }

    public static func nsAppearance(for mode: AppAppearanceMode) -> NSAppearance? {
        switch mode {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    public static func colorScheme(for mode: AppAppearanceMode) -> ColorScheme? {
        switch mode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

public extension Color {
    init?(hex: String?) {
        guard let c = CustomThemeConfig.parseHex(hex) else { return nil }
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }

    func toHexString() -> String {
        let nsColor = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.systemOrange
        return CustomThemeConfig.formatHex(
            r: Double(nsColor.redComponent),
            g: Double(nsColor.greenComponent),
            b: Double(nsColor.blueComponent)
        )
    }
}
