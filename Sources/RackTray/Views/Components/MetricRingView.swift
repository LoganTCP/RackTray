import SwiftUI

public struct MetricRingView: View {
    public let title: String
    public let percent: Double
    public let subtitle: String
    public let baseTint: Color

    public init(title: String, percent: Double, subtitle: String, baseTint: Color = .cyan) {
        self.title = title
        self.percent = percent
        self.subtitle = subtitle
        self.baseTint = baseTint
    }

    private var activeColor: Color {
        if percent >= 90 { return .red }
        if percent >= 75 { return .orange }
        return baseTint
    }

    public var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .stroke(.primary.opacity(0.10), lineWidth: 5.5)

                Circle()
                    .trim(from: 0, to: min(max(percent / 100.0, 0), 1))
                    .stroke(
                        activeColor.gradient,
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(duration: 0.45), value: percent)

                Text("\(Int(percent.rounded()))%")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
