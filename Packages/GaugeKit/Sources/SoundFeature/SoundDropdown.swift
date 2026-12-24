import GaugeCore
import GaugeUI
import SwiftUI

/// What the Dropdown tab of Sound's Settings page can change: the sections, in the order they have
/// until the user moves them.
///
/// The ids are saved in settings and never change.
enum SoundDropdown {
    /// The volume and the outputs to switch to.
    static let outputs = DropdownSection(id: "outputs", title: LocalizedStringResource("Output", bundle: .soundFeature))
    /// The volume of each app.
    static let mixer = DropdownSection(id: "mixer", title: LocalizedStringResource("App volume", bundle: .soundFeature))
    /// The microphones and Mic Mute.
    static let input = DropdownSection(
        id: "input", title: LocalizedStringResource("Microphone", bundle: .soundFeature))

    /// The sections, top to bottom. There is no overview: the volume itself comes first.
    static let sections = [outputs, mixer, input, .apps]

    /// The user's choices, read from `settings`, with Audio MIDI Setup in the apps row.
    @MainActor static func customization(settings: SettingsStore) -> DropdownCustomization {
        DropdownCustomization(
            featureID: SoundMonitor.id, sections: sections, colorWells: [.sectionTitles],
            defaultApps: [SoundMonitor.audioMIDISetupBundleID], settings: settings,
            // Always: without a device, an app or a new enough macOS each says so.
            present: { [outputs.id, mixer.id, input.id] })
    }
}
