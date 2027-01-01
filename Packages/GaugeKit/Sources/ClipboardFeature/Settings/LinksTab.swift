import SwiftUI

/// The rows of Clipboard's Links tab, as sections for the app's form.
struct LinksTab: View {
    @Bindable var settings: ClipboardSettings
    @State private var isAsking = false

    var body: some View {
        Section {
            previews
            Toggle(isOn: $settings.removesTracking) {
                Text("Remove tracking from links", bundle: .module)
                Text("Takes out parts such as utm_source and fbclid when you paste.", bundle: .module)
            }
        } footer: {
            Text(
                """
                With previews on, each site sees your IP address, as when you visit it. Gauge skips links that look \
                like sign-in, password reset or local network links.
                """, bundle: .module
            )
            .foregroundStyle(.secondary)
        }
        .disabled(!settings.isEnabled)
    }

    /// The switch is on only once the user agreed: until then the setting, which it shows, stays as it is.
    private var previews: some View {
        Toggle(
            isOn: Binding {
                settings.linkPreviews
            } set: { isOn in
                if isOn { isAsking = true } else { settings.linkPreviews = false }
            }
        ) {
            Text("Show previews of links", bundle: .module)
            Text("Gauge opens each link you copy to get its title and image.", bundle: .module)
        }
        .confirmationDialog(Text("Show previews of links?", bundle: .module), isPresented: $isAsking) {
            Button {
                settings.linkPreviews = true
            } label: {
                Text("Show Previews", bundle: .module)
            }
            Button(role: .cancel) {
            } label: {
                Text("Cancel", bundle: .module)
            }
        } message: {
            // A dialog shows one text only.
            Text(verbatim: "\(Self.whatHappens)\n\n\(Self.whatIsSkipped)")
        }
    }

    private static var whatHappens: String {
        String(
            localized: """
                Gauge will open each link you copy to get its title and image. Each site sees your IP address, as \
                when you visit it.
                """, bundle: .module)
    }

    private static var whatIsSkipped: String {
        String(
            localized: "Gauge skips links that look like sign-in, password reset or local network links.",
            bundle: .module)
    }
}
