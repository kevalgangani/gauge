import GaugeUI
import SwiftUI

/// The rows of Copy Text's Settings page below its shortcut, as sections for the app's form.
struct CopyTextSettingsView: View {
    @Bindable var settings: CopyTextSettings
    let mayTakePictures: @MainActor () -> Bool
    let askForPermission: @MainActor () -> Void
    /// Has macOS get ready to read a script that was turned on.
    let prepare: @MainActor (MixedScript) -> Void
    @State private var isAllowed = true

    var body: some View {
        Section {
            Toggle(isOn: $settings.joinsLines) {
                Text("Join lines", bundle: .module)
                Text("Makes one line of each paragraph.", bundle: .module)
            }
            Toggle(isOn: $settings.showsNotice) {
                Text("Show what was copied", bundle: .module)
                Text("The start of the text, for a moment.", bundle: .module)
            }
        } footer: {
            Text(
                """
                The text is read on this Mac and goes to the clipboard. If the area has no text but a QR code, \
                what the code says is copied.
                """, bundle: .module
            )
            .foregroundStyle(.secondary)
        }
        .disabled(!settings.isEnabled)
        Section {
            ForEach(MixedScript.allCases, id: \.self) { script in
                Toggle(isOn: $settings[looksFor: script]) { Text(verbatim: script.name) }
                    .onChange(of: settings[looksFor: script]) { _, isOn in if isOn { prepare(script) } }
            }
        } header: {
            Text("Mixed with English", bundle: .module)
        } footer: {
            Text(
                """
                Finds words of these languages in lines that are mostly English. Each one makes reading slower, \
                most of all of large areas. Lines in one language need nothing turned on.
                """, bundle: .module
            )
            .foregroundStyle(.secondary)
        }
        .disabled(!settings.isEnabled)
        Section {
            Toggle(isOn: $settings.showsInMenuBar) {
                Text("Show in menu bar", bundle: .module)
                Text("An icon to copy text and take screenshots.", bundle: .module)
            }
            Toggle(isOn: $settings.keepsRecent) {
                Text("List recently copied texts", bundle: .module)
                Text("The last five, in the icon's menu. Forgotten when Gauge quits.", bundle: .module)
            }
            .disabled(!settings.showsInMenuBar)
        } header: {
            Text("Menu Bar", bundle: .module)
        }
        .disabled(!settings.isEnabled)
        Section {
            LabeledContent {
                if isAllowed {
                    Label {
                        Text("Allowed", bundle: .module).foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "checkmark").foregroundStyle(.green)
                    }
                } else {
                    Button(action: askForPermission) { Text("Open System Settings", bundle: .module) }
                }
            } label: {
                Text("Screen Recording", bundle: .module)
                Text("Needed to see the area you choose.", bundle: .module)
            }
        } header: {
            Text("Permissions", bundle: .module)
        }
        .task {
            // macOS doesn't tell of a change.
            while !Task.isCancelled {
                isAllowed = mayTakePictures()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
