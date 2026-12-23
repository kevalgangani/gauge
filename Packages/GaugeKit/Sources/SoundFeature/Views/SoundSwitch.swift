import SwiftUI

/// A switch of the dropdown: its name at one edge, the switch at the other. The switch keeps the name
/// for VoiceOver.
struct SoundSwitch: View {
    let title: Text
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            title.accessibilityHidden(true)
            Spacer(minLength: 0)
            Toggle(isOn: $isOn) { title }
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}
