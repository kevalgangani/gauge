import SwiftUI

/// A label and its value at the right edge, on one line: the plain row of every dropdown.
///
/// A long label is cut short, never the value. VoiceOver reads the row as one element, a missing
/// value as "No data". In the detail of a ``DisclosureRow`` it is drawn quieter.
public struct ValueRow: View {
    private let label: Text
    private let value: String?
    private let dot: Color?
    private let wraps: Bool
    private let isLoading: Bool
    @Environment(\.isDisclosureDetail) private var isDetail

    /// Creates a row whose label is looked up in a String Catalog.
    ///
    /// - Parameters:
    ///   - label: What the value is, for example "Router".
    ///   - value: The formatted value; `nil` shows "—". ``GaugeCore/LoadState/text(_:)`` leaves it
    ///     empty while loading.
    ///   - dot: The colour of the value's part in a ring, bar or graph, shown as a dot before the label.
    ///   - wraps: Whether a value too long for the line takes a second one, as an IPv6 address does.
    ///   - isLoading: Whether a spinner stands in for the value, for one that takes a while.
    public init(
        label: LocalizedStringResource, value: String?, dot: Color? = nil, wraps: Bool = false,
        isLoading: Bool = false
    ) {
        self.init(text: Text(label), value: value, dot: dot, wraps: wraps, isLoading: isLoading)
    }

    /// Creates a row whose label is already localized, such as a formatted rate.
    public init(
        label: String, value: String?, dot: Color? = nil, wraps: Bool = false, isLoading: Bool = false
    ) {
        self.init(text: Text(verbatim: label), value: value, dot: dot, wraps: wraps, isLoading: isLoading)
    }

    private init(text: Text, value: String?, dot: Color?, wraps: Bool, isLoading: Bool) {
        self.label = text
        self.value = value
        self.dot = dot
        self.wraps = wraps
        self.isLoading = isLoading
    }

    /// The text shown for `value`: the value itself, or "—" when there is none.
    nonisolated static func displayText(_ value: String?) -> String {
        value ?? placeholder
    }

    /// What VoiceOver reads for a value as shown: "—" would read "em dash", and nothing at all
    /// while it is still loading.
    nonisolated static func spokenText(_ value: String?) -> String {
        guard let value, value != placeholder else { return String(localized: "No data", bundle: .module) }
        return value.isEmpty ? String(localized: "Loading", bundle: .module) : value
    }

    /// The row.
    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            if let dot { SeriesDot(color: dot) }
            label
                .foregroundStyle(isDetail ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .layoutPriority(wraps ? 1 : 0)
            Spacer(minLength: 1)
            if isLoading {
                // Shorter than a line of text, so the row doesn't move when the value arrives.
                LoadingIndicator().frame(height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            } else {
                // VoiceOver skips an empty text, so one still loading holds a space.
                Text(verbatim: value == "" ? " " : Self.displayText(value))
                    .accessibilityLabel(Text(verbatim: Self.spokenText(value)))
                    .dropdownValue(lines: wraps ? 2 : 1)
                    .layoutPriority(wraps ? 0 : 1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private nonisolated static let placeholder = "—"
}

extension View {
    /// The look every value at a row's right edge shares.
    func dropdownValue(lines: Int = 1) -> some View { modifier(DropdownValue(lines: lines)) }
}

private struct DropdownValue: ViewModifier {
    let lines: Int
    @Environment(\.isDisclosureDetail) private var isDetail

    func body(content: Content) -> some View {
        content
            .fontWeight(isDetail ? .regular : .semibold)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The dot that ties a label to its colour in a ring, bar or graph.
struct SeriesDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
    }
}
