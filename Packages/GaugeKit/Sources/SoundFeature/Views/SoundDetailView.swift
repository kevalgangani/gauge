import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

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
            VStack(spacing: 6) {
                DropdownHeader(title: SoundMonitor.displayName, context: nil, value: headline, unit: nil)
                if let output = model.current, customization?.isShown(SoundDropdown.outputs.id) == false {
                    hiddenOutput(output)
                }
            }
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
        model.isMuted ? SoundText.muted : model.volume.map { SoundText.volume(Double($0), isMuted: false) }
    }

    /// What would show nowhere while the Output section is hidden, as the header of 1.7.0 had it.
    @ViewBuilder private func hiddenOutput(_ output: AudioDevice) -> some View {
        Group {
            if let headline {
                ValueRow(label: output.name, value: headline)
            } else {
                Text(verbatim: output.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.callout)
    }
}
