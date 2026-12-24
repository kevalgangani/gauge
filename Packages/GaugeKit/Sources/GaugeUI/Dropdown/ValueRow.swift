import SwiftUI

/// A label and its value at the right edge, on one line: the plain row of every dropdown.
///
/// A long label is cut short, never the value. VoiceOver reads the row as one element, a missing
/// value as "No data". In the detail of a ``DisclosureRow`` and in a Combined summary it is drawn
/// quieter.
public struct ValueRow: View {
    private let label: Text
    private let value: String?
    private let dot: Color?
    private let wraps: Bool
    private let isLoading: Bool
    /// The colour of a triangle before the value, for one that is a warning.
    private let warning: Color?
    @Environment(\.isQuietRow) private var isQuiet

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

    /// Creates the line of an overview's reading in a summary.
    init(_ row: OverviewRow) {
        self.init(
            text: Text(row.label), value: row.value, dot: nil, wraps: false, isLoading: false, warning: row.warning)
    }

    private init(
        text: Text, value: String?, dot: Color?, wraps: Bool, isLoading: Bool, warning: Color? = nil
    ) {
        self.label = text
        self.value = value
        self.dot = dot
        self.wraps = wraps
        self.isLoading = isLoading
        self.warning = warning
    }

    /// The text shown for `value`: the value itself, or "—" when there is none. One that is still loading
    /// is a space: VoiceOver skips an empty text, and it isn't as high as a line.
    nonisolated static func displayText(_ value: String?) -> String {
        value == "" ? " " : value ?? placeholder
    }

    /// What VoiceOver reads for a value as shown: "—" would read "em dash", and nothing at all
    /// while it is still loading.
    public nonisolated static func spokenText(_ value: String?) -> String {
        guard let value, value != placeholder else { return String(localized: "No data", bundle: .module) }
        return value.isEmpty ? String(localized: "Loading", bundle: .module) : value
    }

    /// The row.
    public var body: some View {
        RowLineLayout(wraps: wraps) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if let dot { SeriesDot(color: dot) }
                label
                    .foregroundStyle(isQuiet ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                    // A name longer than its place in some languages, such as "Fan 2, fastest", gets a
                    // little smaller before it is cut.
                    .minimumScaleFactor(0.8)
            }
            if isLoading {
                // Shorter than a line of text, so the row doesn't move when the value arrives.
                LoadingIndicator().frame(height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if let warning {
                        Image(systemName: WarningLabel.symbolName)
                            .imageScale(.small)
                            .foregroundStyle(warning)
                            .accessibilityHidden(true)
                    }
                    RowValue(text: value, lines: wraps ? 2 : 1)
                        .environment(\.isQuietRow, isQuiet && warning == nil)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private nonisolated static let placeholder = "—"
}
