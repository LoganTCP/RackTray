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

/// Sends native macOS notifications via `UNUserNotificationCenter` when running inside a `.app` bundle,
/// and safely falls back to native macOS `osascript` notifications when executed directly via `swift run`
/// (avoiding `UNUserNotificationCenter.current()`'s `bundleProxyForCurrentProcess is nil` crash).
public actor NotificationService {
    public static var isRunningInsideAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app" &&
        Bundle.main.bundleIdentifier != nil
    }

    private var hasRequestedAuthorization = false

    public init() {}

    public func requestPermissionIfPossible() async {
        guard Self.isRunningInsideAppBundle, !hasRequestedAuthorization else { return }
        hasRequestedAuthorization = true
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    @discardableResult
    public func sendNotification(
        title: String,
        subtitle: String = "",
        body: String
    ) async -> NotificationDeliveryResult {
        if Self.isRunningInsideAppBundle {
            return await deliverViaUserNotificationCenter(title: title, subtitle: subtitle, body: body)
        } else {
            return await deliverViaAppleScriptFallback(title: title, subtitle: subtitle, body: body)
        }
    }

    private func deliverViaUserNotificationCenter(
        title: String,
        subtitle: String,
        body: String
    ) async -> NotificationDeliveryResult {
        let center = UNUserNotificationCenter.current()
        if !hasRequestedAuthorization {
            hasRequestedAuthorization = true
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }

        let content = UNMutableNotificationContent()
        content.title = title
        if !subtitle.isEmpty {
            content.subtitle = subtitle
        }
        content.body = body
        content.sound = .default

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
                detail: "Delivered via UNUserNotificationCenter"
            )
        } catch {
            // Fall back if notifications were denied or unavailable
            return await deliverViaAppleScriptFallback(title: title, subtitle: subtitle, body: body)
        }
    }

    private func deliverViaAppleScriptFallback(
        title: String,
        subtitle: String,
        body: String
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
                        detail: "Delivered via macOS Notification fallback (swift run mode)"
                    ))
                } else {
                    continuation.resume(returning: NotificationDeliveryResult(
                        usedUserNotificationCenter: false,
                        delivered: false,
                        detail: "Notification fallback exited with status \(proc.terminationStatus)"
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
