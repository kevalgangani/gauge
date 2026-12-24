import SwiftUI

/// The first line of the outputs and of the microphones: a button that mutes, the slider, and the volume
/// as text.
struct SoundVolumeRow<MuteButton: View>: View {
    /// What VoiceOver calls the slider.
    let label: Text
    let level: SoundLevel
    /// Whether nothing is heard, so the text says "Muted".
    let isMuted: Bool
    /// Whether the slider can't be moved for now.
    var isLocked = false
    @ViewBuilder let muteButton: MuteButton

    var body: some View {
        let text = SoundText.volume(level.volume() ?? 0, isMuted: isMuted)
        HStack(spacing: 8) {
            muteButton
            SoundSlider(level: level, isMuted: isMuted, label: label, spokenValue: text).disabled(isLocked)
            Text(verbatim: text).soundVolumeColumn().accessibilityHidden(true)
        }
    }
}
