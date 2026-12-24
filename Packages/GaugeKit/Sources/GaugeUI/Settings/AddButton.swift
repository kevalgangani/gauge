import SwiftUI

/// The last row of a list in Settings that can grow: a plus, and what it adds.
public struct AddButton: View {
    private let title: Text
    private let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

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
        .foregroundStyle(color.opacity(isEnabled ? 1 : 0.5))
    }

    /// The accent colour. With Increase Contrast macOS makes it darker, for white text to stand on: as text on
    /// a dark page it would be hard to read.
    private var color: Color {
        colorScheme == .dark && contrast == .increased ? .lighter(.controlAccentColor, by: 0.35) : .accentColor
    }
}
