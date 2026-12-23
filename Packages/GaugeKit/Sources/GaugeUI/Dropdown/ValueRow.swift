import SwiftUI

/// A label leading and a value trailing in monospaced digits and `.secondary`; nil shows "—".
public struct ValueRow: View {
    private let label: Text
    private let value: String?

    /// Creates a row whose label is looked up in a String Catalog.
    public init(label: LocalizedStringResource, value: String?) {
        self.label = Text(label)
        self.value = value
    }

    /// Creates a row whose label is already localized, such as a formatted rate.
    public init(label: String, value: String?) {
        self.label = Text(verbatim: label)
        self.value = value
    }

    /// The text shown for `value`: the value itself, or "—" when there is none.
    static func displayText(_ value: String?) -> String {
        value ?? placeholder
    }

    /// What VoiceOver reads for `value`: the value itself, or "No data", as "—" reads "em dash".
    nonisolated static func spokenText(_ value: String?) -> String {
        value ?? String(localized: "No data", bundle: .module)
    }

    /// The row.
    public var body: some View {
        HStack(spacing: Self.spacing) {
            label
            Spacer(minLength: Self.spacing)
            Text(verbatim: Self.displayText(value))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private static let placeholder = "—"
    private static let spacing: CGFloat = 8
}
