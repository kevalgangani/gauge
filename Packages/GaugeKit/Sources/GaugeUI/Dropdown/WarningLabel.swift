import SwiftUI

/// A sentence about something that went wrong, behind a yellow triangle, over as many lines as it needs.
public struct WarningLabel: View {
    private let text: Text

    /// Creates a warning that says `text`.
    public init(_ text: Text) {
        self.text = text
    }

    /// The warning.
    public var body: some View {
        Label {
            text.fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}
