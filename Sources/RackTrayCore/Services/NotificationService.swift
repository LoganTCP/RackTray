import Foundation
import UserNotifications

public struct NotificationDeliveryResult: Sendable, Equatable {
    public let usedUserNotificationCenter: Bool
    public let delivered: Bool
    public let detail: String

    public init(usedUserNotificationCenter: Bool, delivered: Bool, detail: String) {
        self.usedUserNotificationCenter = usedUserNotificationCenter
        self.delivered = delivered
        self.detail = detail
    }
}

/// Ensures macOS displays notification banners & plays sound even when RackTray's popover is active in the foreground,
/// and routes notification clicks (e.g. Update Available → Settings → Updates) back to the app.
private final class ForegroundNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var routeHandler: (@Sendable (String) -> Void)?

    func setRouteHandler(_ handler: (@Sendable (String) -> Void)?) {
        lock.withLock {
            routeHandler = handler
        }
    }

    private func currentRouteHandler() -> (@Sendable (String) -> Void)? {
        lock.withLock {
            routeHandler
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let route = response.notification.request.content.userInfo["route"] as? String
        guard let route, !route.isEmpty else { return }
        currentRouteHandler()?(route)
    }
}

/// Sends native macOS notifications via `UNUserNotificationCenter` when running inside a `.app` bundle,
/// and safely falls back to native macOS `osascript` notifications when executed directly via `swift run`
/// (avoiding `UNUserNotificationCenter.current()`'s `bundleProxyForCurrentProcess is nil` crash).
public actor NotificationService {
    public static var isRunningInsideAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app" &&
        Bundle.main.bundleIdentifier != nil
    }

    private let foregroundDelegate = ForegroundNotificationDelegate()
    private var hasConfiguredDelegate = false
    private var hasRequestedAuthorization = false

    public init() {}

    public func setRouteHandler(_ handler: (@Sendable (String) -> Void)?) {
        foregroundDelegate.setRouteHandler(handler)
        if Self.isRunningInsideAppBundle && !hasConfiguredDelegate {
            UNUserNotificationCenter.current().delegate = foregroundDelegate
            hasConfiguredDelegate = true
        }
    }

    public func requestPermissionIfPossible() async {
        guard Self.isRunningInsideAppBundle else { return }
        let center = UNUserNotificationCenter.current()
        if !hasConfiguredDelegate {
            center.delegate = foregroundDelegate
            hasConfiguredDelegate = true
        }
        guard !hasRequestedAuthorization else { return }
        hasRequestedAuthorization = true
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    @discardableResult
    public func sendNotification(
        title: String,
        subtitle: String = "",
        body: String,
        actionRoute: String? = nil
    ) async -> NotificationDeliveryResult {
        if Self.isRunningInsideAppBundle {
            return await deliverViaUserNotificationCenter(
                title: title,
                subtitle: subtitle,
                body: body,
                actionRoute: actionRoute
            )
        } else {
            return await deliverViaAppleScriptFallback(title: title, subtitle: subtitle, body: body)
        }
    }

    private nonisolated static func fetchAuthorizationStatus(
        center: UNUserNotificationCenter
    ) async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            center.getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    private func deliverViaUserNotificationCenter(
        title: String,
        subtitle: String,
        body: String,
        actionRoute: String?
    ) async -> NotificationDeliveryResult {
        let center = UNUserNotificationCenter.current()
        if !hasConfiguredDelegate {
            center.delegate = foregroundDelegate
            hasConfiguredDelegate = true
        }

        let authStatus = await Self.fetchAuthorizationStatus(center: center)
        var authorized = authStatus == .authorized || authStatus == .provisional

        if authStatus == .notDetermined {
            hasRequestedAuthorization = true
            do {
                authorized = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                // Ad-hoc / non-Applications launch can occasionally reject UNUserNotificationCenter; fall back cleanly.
                return await deliverViaAppleScriptFallback(
                    title: title,
                    subtitle: subtitle,
                    body: body,
                    reasonPrefix: "Fallback used (\(error.localizedDescription))"
                )
            }
        }

        guard authorized else {
            let fallback = await deliverViaAppleScriptFallback(
                title: title,
                subtitle: subtitle,
                body: body,
                reasonPrefix: "Enable RackTray in System Settings → Notifications (used fallback)"
            )
            return fallback
        }

        let content = UNMutableNotificationContent()
        content.title = title
        if !subtitle.isEmpty {
            content.subtitle = subtitle
        }
        content.body = body
        content.sound = .default
        if let actionRoute, !actionRoute.isEmpty {
            content.userInfo = ["route": actionRoute]
        }

        let request = UNNotificationRequest(
            identifier: "com.racktray.hud.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )

        do {
            try await center.add(request)
            return NotificationDeliveryResult(
                usedUserNotificationCenter: true,
                delivered: true,
                detail: "Delivered via macOS Notification Center"
            )
        } catch {
            return await deliverViaAppleScriptFallback(
                title: title,
                subtitle: subtitle,
                body: body,
                reasonPrefix: "Fallback used (\(error.localizedDescription))"
            )
        }
    }

    private func deliverViaAppleScriptFallback(
        title: String,
        subtitle: String,
        body: String,
        reasonPrefix: String? = nil
    ) async -> NotificationDeliveryResult {
        let script = """
        on run argv
            set notifTitle to item 1 of argv
            set notifSubtitle to item 2 of argv
            set notifBody to item 3 of argv
            if notifSubtitle is "" then
                display notification notifBody with title notifTitle sound name "Glass"
            else
                display notification notifBody with title notifTitle subtitle notifSubtitle sound name "Glass"
            end if
        end run
        """

        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script, title, subtitle, body]
            process.standardOutput = Pipe()
            process.standardError = Pipe()

            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: NotificationDeliveryResult(
                        usedUserNotificationCenter: false,
                        delivered: true,
                        detail: reasonPrefix ?? "Delivered via macOS Notification fallback"
                    ))
                } else {
                    continuation.resume(returning: NotificationDeliveryResult(
                        usedUserNotificationCenter: false,
                        delivered: false,
                        detail: "Notification delivery failed (exit \(proc.terminationStatus)). Check System Settings → Notifications."
                    ))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(returning: NotificationDeliveryResult(
                    usedUserNotificationCenter: false,
                    delivered: false,
                    detail: error.localizedDescription
                ))
            }
        }
    }
}
