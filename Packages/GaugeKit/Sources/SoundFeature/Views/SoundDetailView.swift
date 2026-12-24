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
        SectionedDropdown(customization: customization, sections: SoundDropdown.sections) {
            VStack(spacing: 6) {
                DropdownHeader(title: SoundMonitor.displayName, value: isOutputFirst ? nil : headline)
                if customization?.isShown(SoundDropdown.outputs.id) == false, let output = model.current {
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

    /// Whether the slider says the volume in Combined, which shows the first section. Else the volume
    /// stands beside the module's name there.
    private var isOutputFirst: Bool {
        (customization?.visibleSectionIDs.first ?? SoundDropdown.outputs.id) == SoundDropdown.outputs.id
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
