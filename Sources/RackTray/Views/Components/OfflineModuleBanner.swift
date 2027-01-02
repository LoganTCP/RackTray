import SwiftUI

/// Reusable offline status overlay that keeps the underlying card layout intact,
/// dims/desaturates last-known telemetry, expands compact/idle cards so the banner
/// never overflows past card edges, and adapts cleanly for Dark and Light mode.
public struct OfflineModuleOverlay<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    let isOffline: Bool
    let errorMessage: String?
    let lastUpdated: Date?
    let compact: Bool
    let onRetry: (() -> Void)?
    let content: Content

    public init(
        isOffline: Bool,
        errorMessage: String?,
        lastUpdated: Date?,
        compact: Bool = false,
        onRetry: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.isOffline = isOffline
        self.errorMessage = errorMessage
        self.lastUpdated = lastUpdated
        self.compact = compact
        self.onRetry = onRetry
        self.content = content()
    }

    public var body: some View {
        if isOffline {
            // Using ZStack instead of .overlay guarantees the parent container expands to at least
            // the offline banner's natural height on compact/idle cards (no edge overhang or clipping).
            ZStack {
                content
                    .saturation(0.15)
                    .opacity(colorScheme == .dark ? 0.36 : 0.44)
                    .allowsHitTesting(false)

                offlineBanner
                    .padding(compact ? 2 : 4)
            }
            .frame(maxWidth: .infinity)
        } else {
            content
        }
    }

    private var offlineBanner: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let surfaceFill = colorScheme == .dark
            ? Color.black.opacity(0.64)
            : Color.white.opacity(0.86)
        let borderColor = colorScheme == .dark
            ? Color.white.opacity(0.18)
            : Color.black.opacity(0.12)

        return VStack(spacing: compact ? 4 : 5) {
            HStack(spacing: 5) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                    .foregroundStyle(.orange)
                Text("Offline")
                    .font(.system(size: compact ? 11 : 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                if !compact, let lastUpdated {
                    Text("· \(Self.relativeTimeText(since: lastUpdated))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if !compact, let errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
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
        .padding(.horizontal, compact ? 9 : 11)
        .padding(.vertical, compact ? 6 : 8)
        .frame(maxWidth: compact ? 156 : 260)
        .background(surfaceFill, in: shape)
        .background(.ultraThinMaterial, in: shape)
        .overlay(
            shape.strokeBorder(borderColor, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.10), radius: 6, y: 2)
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
                    .lineLimit(1)
                Text(errorMessage)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            if let onRetry {
                Button("Retry", action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .layoutPriority(1)
            }
        }
        .padding(8)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
