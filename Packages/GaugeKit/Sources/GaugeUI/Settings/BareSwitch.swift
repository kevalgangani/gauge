import SwiftUI

/// A switch without its name, for a row that shows the name itself. VoiceOver reads the name and can
/// press it.
public struct BareSwitch: View {
    private let name: Text
    private let isOn: Binding<Bool>

    /// Creates the switch. `name` is what VoiceOver calls it.
    public init(_ name: Text, isOn: Binding<Bool>) {
        self.name = name
        self.isOn = isOn
    }

    /// The switch.
    public var body: some View {
        Toggle(isOn: isOn) { name }
            .toggleStyle(.switch)
            .labelsHidden()
            // With its label hidden, macOS lets VoiceOver read a switch but not press it (seen in 27.3).
            .accessibilityAction { isOn.wrappedValue.toggle() }
    }
}
