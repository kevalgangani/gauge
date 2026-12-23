import SwiftUI

/// One entry in a ``LegendRow``: a coloured dot, a label and the live value.
public struct LegendItem: Sendable {
    /// The series colour; use a ``GaugeColor`` member. `nil` draws no dot and shows the
    /// entry in secondary text, for a figure with no series in the graph (such as CPU idle).
    public let color: Color?
    /// The series name, for example "User".
    public let label: LocalizedStringResource
    /// The formatted live value, for example "27%"; empty while loading, so only the dot and label show.
    public let value: String

    /// Creates a legend entry.
    public init(color: Color?, label: LocalizedStringResource, value: String) {
        self.color = color
        self.label = label
        self.value = value
    }
}

/// The legend under a graph: coloured dots with live values, in caption type.
public struct LegendRow: View {
    private let items: [LegendItem]

    /// Creates a legend from `items`, shown leading to trailing in order.
    public init(items: [LegendItem]) {
        self.items = items
    }

    /// The legend; nothing without entries, so a section doesn't leave space for it either.
    /// Entries too wide for one line take two.
    @ViewBuilder public var body: some View {
        if !items.isEmpty {
            ViewThatFits(in: .horizontal) {
                line(items[...])
                VStack(alignment: .leading, spacing: 2) {
                    line(items.prefix((items.count + 1) / 2))
                    line(items.dropFirst((items.count + 1) / 2))
                }
            }
            .font(.caption)
        }
    }

    private func line(_ entries: ArraySlice<LegendItem>) -> some View {
        HStack(spacing: 12) {
            ForEach(entries.indices, id: \.self) { index in
                entry(entries[index])
            }
            Spacer(minLength: 0)
        }
    }

    private func entry(_ item: LegendItem) -> some View {
        HStack(spacing: 4) {
            if let color = item.color {
                SeriesDot(color: color)
            }
            Text(item.label)
            if !item.value.isEmpty {
                Text(verbatim: item.value).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(item.color == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
