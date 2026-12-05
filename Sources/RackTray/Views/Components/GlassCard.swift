import SwiftUI

/// macOS Tahoe-inspired glass container using native Liquid Glass on macOS 26+
/// with a refined `.ultraThinMaterial` fallback on macOS 15.
public struct GlassCard<Content: View>: View {
    private let cornerRadius: CGFloat
    private let padding: CGFloat
    private let tint: Color?
    private let content: Content

    public init(
        cornerRadius: CGFloat = 14,
        padding: CGFloat = 12,
        tint: Color? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.tint = tint
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tint ?? Color.clear, in: shape)
                .glassEffect(.regular, in: shape)
                .overlay(
                    shape
                        .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                )
        } else {
            materialFallback(shape: shape)
        }
        #else
        materialFallback(shape: shape)
        #endif
    }

    private func materialFallback(shape: RoundedRectangle) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: shape)
            .background(tint ?? Color.clear, in: shape)
            .overlay(
                shape
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

public struct SectionHeaderRow: View {
    public let title: String
    public let systemImage: String
    public let tint: Color
    public let trailingText: String?

    public init(
        title: String,
        systemImage: String,
        tint: Color = .accentColor,
        trailingText: String? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.trailingText = trailingText
    }

    public var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            if let trailingText, !trailingText.isEmpty {
                Text(trailingText)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
