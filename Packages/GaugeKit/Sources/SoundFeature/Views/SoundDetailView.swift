import GaugeCore
import GaugeUI
import SwiftUI

/// The Sound dropdown: the volume and the outputs, the volume of each app, and the microphones, in
/// the user's order.
struct SoundDetailView: View {
    let model: SoundModel
    let microphone: MicrophoneModel
    let appAudio: AppAudioModel
    let customization: DropdownCustomization?
    @State private var scrolls = SliderScrolls()

    var body: some View {
        SectionedDropdown(
            customization: customization, sections: SoundDropdown.sections,
            present: [SoundDropdown.outputs.id, SoundDropdown.mixer.id, SoundDropdown.input.id]
        ) {
            // The value isn't drawn here: Combined shows it beside the module's name.
            DropdownHeader(title: SoundMonitor.displayName, context: nil, value: headline, unit: nil)
        } section: { id in
            switch id {
            case SoundDropdown.outputs.id: SoundOutputsSection(model: model)
            case SoundDropdown.mixer.id: SoundAppsSection(appAudio: appAudio, sound: model)
            case SoundDropdown.input.id: SoundMicrophoneSection(microphone: microphone)
            default: EmptyView()
            }
        }
        .environment(\.sliderScrolls, scrolls)
    }

    private var headline: String? {
        model.isMuted ? SoundText.muted : model.volume.map { Formatters.percent(Double($0)) }
    }
}
