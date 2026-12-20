import SwiftUI

/// Reusable offline status overlay that keeps the underlying card layout intact,
/// dims/desaturates last-known telemetry, and adapts cleanly for Dark and Light mode.
public struct OfflineModuleOverlay<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    let isOffline: Bool
    let errorMessage: String?
    let lastUpdated: Date?
    let onRetry: (() -> Void)?
    let content: Content

    public init(
        isOffline: Bool,
        errorMessage: String?,
        lastUpdated: Date?,
        onRetry: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.isOffline = isOffline
        self.errorMessage = errorMessage
        self.lastUpdated = lastUpdated
        self.onRetry = onRetry
        self.content = content()
    }

    public var body: some View {
        if isOffline {
            content
                .saturation(0.15)
                .opacity(colorScheme == .dark ? 0.36 : 0.44)
                .allowsHitTesting(false)
                .overlay {
                    offlineBanner
                        .padding(6)
                }
        } else {
            content
        }
    }

    private var offlineBanner: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let surfaceFill = colorScheme == .dark
            ? Color.black.opacity(0.62)
            : Color.white.opacity(0.84)
        let borderColor = colorScheme == .dark
            ? Color.white.opacity(0.18)
            : Color.black.opacity(0.12)

        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.orange)
                Text("Offline")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                if let lastUpdated {
                    Text("· \(Self.relativeTimeText(since: lastUpdated))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            if let errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if let onRetry {
                Button(action: onRetry) {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: 270)
        .background(surfaceFill, in: shape)
        .background(.ultraThinMaterial, in: shape)
        .overlay(
            shape.strokeBorder(borderColor, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 8, y: 3)
    }

    private static func relativeTimeText(since date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return "last seen \(formatter.localizedString(for: date, relativeTo: Date()))"
    }
}

/// Compact inline offline card used when a module is unreachable and has no prior snapshot.
public struct OfflineModuleInlineBanner: View {
    let title: String
    let errorMessage: String
    let onRetry: (() -> Void)?

    public init(title: String, errorMessage: String, onRetry: (() -> Void)? = nil) {
        self.title = title
        self.errorMessage = errorMessage
        self.onRetry = onRetry
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(errorMessage)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            if let onRetry {
                Button("Retry", action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
        }
        .padding(8)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
