import SwiftUI

/// The first line of the outputs and of the microphones: a button that mutes, the slider, and the volume
/// as text.
struct SoundVolumeRow<MuteButton: View>: View {
    /// What VoiceOver calls the slider.
    let label: Text
    /// The volume, read from the model at every step (``SoundSlider/volume``).
    @Binding var volume: Double
    /// Whether nothing is heard, so the text says "Muted".
    let isMuted: Bool
    /// Whether the slider can't be moved for now.
    var isLocked = false
    @ViewBuilder let muteButton: MuteButton

    var body: some View {
        let text = SoundText.volume(volume, isMuted: isMuted)
        HStack(spacing: 8) {
            muteButton
            SoundSlider(volume: $volume, isMuted: isMuted, label: label, spokenValue: text).disabled(isLocked)
            Text(verbatim: text).soundVolumeColumn().accessibilityHidden(true)
        }
    }
}

/// A sentence in place of something, or about it: grey, on as many lines as it needs.
struct SoundNote: View {
    let text: Text

    init(_ text: Text) {
        self.text = text
    }

    var body: some View {
        text.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
