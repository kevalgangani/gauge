import SwiftUI

/// A row of a dropdown with a switch: its name at one edge, the switch at the other. A name too long
/// for the line wraps. VoiceOver reads one switch with that name.
public struct SwitchRow: View {
    private let title: Text
    @Binding private var isOn: Bool

    /// Creates a row called `title`.
    public init(_ title: Text, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    /// The row.
    public var body: some View {
        HStack(spacing: 8) {
            title.fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            Spacer(minLength: 0)
            Toggle(isOn: $isOn) { title }
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}
