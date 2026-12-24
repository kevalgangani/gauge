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

/// Instead of the devices while they can't be read: nobody knows then whether there are any.
struct SoundNoData: View {
    var body: some View {
        SoundNote(Text(verbatim: "—")).accessibilityLabel(Text("No data", bundle: .module))
    }
}
