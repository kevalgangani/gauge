import AppKit
import SwiftUI

/// A switch without its name, for a row that shows the name itself. VoiceOver reads the name and can
/// press it.
public struct BareSwitch<Name: View>: View {
    private let isOn: Binding<Bool>
    private let name: Name
    @Environment(\.backgroundProminence) private var backgroundProminence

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
            // On a selected row, which is in the accent colour itself, only the knob would be seen.
            .tint(backgroundProminence == .increased ? SelectedRowTrack.color : nil)
            // With its label hidden, macOS lets VoiceOver read a switch in a form or a list, but not press
            // it (seen in 27.3).
            .accessibilityAction { isOn.wrappedValue.toggle() }
    }
}

private enum SelectedRowTrack {
    /// The selection's own colour made lighter, whichever accent colour the user has.
    static let color = Color(
        nsColor: NSColor(name: nil) { appearance in
            var color = NSColor.white
            appearance.performAsCurrentDrawingAppearance {
                let selection = NSColor.selectedContentBackgroundColor.usingColorSpace(.sRGB)
                color = selection?.blended(withFraction: 0.42, of: .white) ?? color
            }
            return color
        })
}

extension BareSwitch where Name == Text {
    /// Creates the switch. `name` is what VoiceOver calls it.
    public init(_ name: Text, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { name }
    }
}
