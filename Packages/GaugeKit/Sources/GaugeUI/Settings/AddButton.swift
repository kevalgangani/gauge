import SwiftUI

/// The last row of a list in Settings that can grow: a plus, and what it adds.
public struct AddButton: View {
    private let title: Text
    private let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    /// Creates the button. `title` says what is added, for example "Add Item".
    public init(_ title: Text, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    /// The button.
    public var body: some View {
        Button(action: action) {
            Label {
                title
            } icon: {
                Image(systemName: "plus")
            }
        }
        // Not the link style, which looks the same: VoiceOver would call it a link.
        .buttonStyle(.borderless)
        // A colour of its own doesn't get paler by itself.
        .foregroundStyle(Color.accentColor.opacity(isEnabled ? 1 : 0.5))
    }
}
