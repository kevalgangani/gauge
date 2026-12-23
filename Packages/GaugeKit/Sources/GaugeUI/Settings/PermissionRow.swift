import SwiftUI

/// A settings row that says macOS doesn't let Gauge do something, with a button that helps:
/// one that asks, or opens the right page of System Settings. Show it only while that is so.
public struct PermissionRow: View {
    private let text: Text
    private let button: Text
    private let action: @MainActor () -> Void

    /// Creates the row. `text` says what is missing, `button` names what `action` does.
    public init(_ text: Text, button: Text, action: @escaping @MainActor () -> Void) {
        self.text = text
        self.button = button
        self.action = action
    }

    /// The row.
    public var body: some View {
        LabeledContent {
            Button(action: action) { button }
        } label: {
            Label {
                text
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            }
        }
    }
}
