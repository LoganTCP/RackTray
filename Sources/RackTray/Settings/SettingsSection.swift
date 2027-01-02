import SwiftUI

public enum SettingsSection: String, CaseIterable, Identifiable, Sendable, Hashable {
    case lookAndFeel
    case shortcuts
    case proxmox
    case media
    case backup
    case notifications
    case general
    case updates
    case about

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lookAndFeel: return "Look & Feel"
        case .shortcuts: return "Shortcuts"
        case .proxmox: return "Proxmox VE"
        case .media: return "Media Pipeline"
        case .backup: return "Folder Backup"
        case .notifications: return "Notifications"
        case .general: return "General"
        case .updates: return "Updates"
        case .about: return "About"
        }
    }

    public var symbolName: String {
        switch self {
        case .lookAndFeel: return "paintpalette.fill"
        case .shortcuts: return "square.grid.3x2.fill"
        case .proxmox: return "server.rack"
        case .media: return "opticaldisc"
        case .backup: return "arrow.up.forward.app.fill"
        case .notifications: return "bell.badge.fill"
        case .general: return "slider.horizontal.3"
        case .updates: return "arrow.down.circle.fill"
        case .about: return "info.circle.fill"
        }
    }

    public var searchKeywords: String {
        switch self {
        case .lookAndFeel:
            return "look feel theme color appearance dark light system custom hex menu bar icon widget desktop glass"
        case .shortcuts:
            return "additional shortcuts quick links browser url favicon icon custom image github bar show hide visibility smb share finder mount dropdown nas server"
        case .proxmox:
            return "proxmox ve host ip port api token secret keychain lxc containers watched zfs node multi cluster power start stop restart shutdown tls self signed show hide visibility module"
        case .media:
            return "media pipeline arm disc ripper engram tv episode review needed loguru handbrake server docker ssh container multi instance movies shows http endpoint log file web gui port 5800 8000 8080 path api key show hide visibility module"
        case .backup:
            return "folder backup profiles multiple rsync one way no delete cleanup server excluded skip ignore patterns permissions library source destination ssh smb mounted share finder mount schedule automatic hourly daily weekly missed wake launch catch up show hide visibility module"
        case .notifications:
            return "notifications alerts test notification rip engram review needed encode backup completion missed catch up wake scheduled update sound banner"
        case .general:
            return "general start login poll interval demo mode desktop widget float lock size config json reveal auto fit setup wizard"
        case .updates:
            return "updates automatic check download install version release github upgrade new"
        case .about:
            return "about racktray version license mit github wiki credits acknowledgements"
        }
    }

    public func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        let terms = trimmed.split(separator: " ").map(String.init)
        let haystack = "\(title.lowercased()) \(searchKeywords)"
        return terms.allSatisfy { haystack.contains($0) }
    }
}
