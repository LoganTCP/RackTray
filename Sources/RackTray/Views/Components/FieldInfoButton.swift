import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

/// Compact `(i)` icon button that displays an example format & quick setup hint popover on click.
public struct FieldInfoButton: View {
    public let title: String
    public let example: String?
    public let detail: String

    @ViewState private var isPresented = false

    public init(title: String, example: String? = nil, detail: String) {
        self.title = title
        self.example = example
        self.detail = detail
    }

    public var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Show example & format")
        .popover(isPresented: $isPresented, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))

                if let example, !example.isEmpty {
                    Text(example)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }

                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(11)
            .frame(width: 260)
        }
    }
}
