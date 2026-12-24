import SwiftUI

/// A sentence in a dropdown, in place of something or about it: grey, on as many lines as it needs. Below a
/// row or a list it is smaller, with `.font(.caption)`.
public struct DropdownNote: View {
    private let text: Text

    /// Creates the note.
    public init(_ text: Text) {
        self.text = text
    }

    /// The note.
    public var body: some View {
        text.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
