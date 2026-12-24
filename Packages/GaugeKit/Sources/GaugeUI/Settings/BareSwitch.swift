import SwiftUI

/// A switch without its name, for a row that shows the name itself. VoiceOver reads the name and can
/// press it.
public struct BareSwitch<Name: View>: View {
    private let isOn: Binding<Bool>
    private let name: Name

    /// Creates the switch. `name` is what VoiceOver calls it.
    public init(isOn: Binding<Bool>, @ViewBuilder name: () -> Name) {
        self.isOn = isOn
        self.name = name()
    }

    /// The switch.
    public var body: some View {
        Toggle(isOn: isOn) { name }
            .toggleStyle(.switch)
            .labelsHidden()
            // With its label hidden, macOS lets VoiceOver read a switch in a form or a list, but not press
            // it (seen in 27.3).
            .accessibilityAction { isOn.wrappedValue.toggle() }
    }
}

extension BareSwitch where Name == Text {
    /// Creates the switch. `name` is what VoiceOver calls it.
    public init(_ name: Text, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { name }
    }
}
