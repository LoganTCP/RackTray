import SwiftUI

/// Resolves to SwiftUI's `State<Value>` property wrapper directly, avoiding the
/// `SwiftUIMacros` compiler plugin requirement when building with CommandLineTools-only `swift run`.
private typealias ViewState<Value> = SwiftUI.State<Value>

public struct StatusPill: View {
    public let label: String
    public let color: Color
    public let isPulsing: Bool

    public init(label: String, color: Color, isPulsing: Bool = false) {
        self.label = label
        self.color = color
        self.isPulsing = isPulsing
    }

    @ViewState private var pulse = false

    public var body: some View {
        HStack(spacing: 5) {
            ZStack {
                if isPulsing {
                    Circle()
                        .fill(color.opacity(0.45))
                        .frame(width: 10, height: 10)
                        .scaleEffect(pulse ? 1.45 : 0.75)
                        .opacity(pulse ? 0.0 : 0.8)
                        .animation(.easeOut(duration: 1.2).repeatForever(autoreverses: false), value: pulse)
                }
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
            }
            .frame(width: 10, height: 10)

            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(color.opacity(0.14), in: Capsule())
        .overlay(
            Capsule().strokeBorder(color.opacity(0.28), lineWidth: 0.6)
        )
        .onAppear {
            if isPulsing { pulse = true }
        }
    }
}
