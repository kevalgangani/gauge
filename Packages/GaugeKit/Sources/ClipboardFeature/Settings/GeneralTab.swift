import GaugeUI
import SwiftUI

/// The rows of Clipboard's General tab below its shortcuts, as sections for the app's form.
struct GeneralTab: View {
    @Bindable var settings: ClipboardSettings

    var body: some View {
        Section {
            Toggle(isOn: $settings.showsInMenuBar) { Text("Show in menu bar", bundle: .module) }
        }
        .disabled(!settings.isEnabled)
    }
}
