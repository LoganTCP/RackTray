import Foundation
import ServiceManagement

public enum LoginItemError: LocalizedError, Sendable {
    case requiresAppBundle
    case registrationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .requiresAppBundle:
            return "Start at Login requires running RackTray.app (not available in bare swift run mode)."
        case .registrationFailed(let detail):
            return "Could not update Start at Login: \(detail)"
        }
    }
}

/// Manages the native macOS Login Item registration via `SMAppService.mainApp`.
public struct LoginItemService: Sendable {
    public init() {}

    public var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app" &&
        Bundle.main.bundleIdentifier != nil
    }

    public var isEnabled: Bool {
        guard isAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    public var statusNote: String? {
        guard isAvailable else {
            return "Install & open RackTray.app to enable Start at Login."
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            return nil
        case .requiresApproval:
            return "Requires approval in System Settings → General → Login Items."
        case .notRegistered, .notFound:
            return nil
        @unknown default:
            return nil
        }
    }

    public func setEnabled(_ enabled: Bool) throws {
        guard isAvailable else {
            throw LoginItemError.requiresAppBundle
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            throw LoginItemError.registrationFailed(error.localizedDescription)
        }
    }
}
