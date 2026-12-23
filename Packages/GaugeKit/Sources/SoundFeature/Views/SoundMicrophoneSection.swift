import GaugeCore
import GaugeUI
import SwiftUI

/// The Microphone section: the level of the input in use, the inputs to record from, and the switch
/// that mutes them all (Mic Mute).
struct SoundMicrophoneSection: View {
    let microphone: MicrophoneModel

    var body: some View {
        Tile(
            title: SoundDropdown.input.title,
            qualifier: microphone.isMicMuted ? String(localized: "Mic Mute On", bundle: .module) : nil
        ) {
            VStack(alignment: .leading, spacing: 4) {
                level
                if microphone.inputs.isEmpty {
                    Text("No input devices.", bundle: .module).foregroundStyle(.secondary)
                }
                ForEach(microphone.inputs) { device in
                    SoundDeviceRow(
                        device, symbol: SoundRules.inputSymbol(device),
                        isSelected: device.uid == microphone.current?.uid
                    ) { microphone.select(device) }
                }
                preferredNote
            }
            muteSwitch
            if let warning = microphone.warning { WarningLabel(Self.text(warning)) }
        }
    }

    @ViewBuilder private var level: some View {
        if microphone.canSetVolume {
            let level = Double(microphone.volume ?? 0)
            let text = microphone.isMicMuted ? SoundText.muted : Formatters.percent(level)
            HStack(spacing: 8) {
                muteButton
                SoundSlider(
                    volume: Binding(
                        get: { Double(microphone.volume ?? 0) }, set: { microphone.setVolume(Float($0)) }),
                    isMuted: microphone.isMicMuted, label: Text("Input level", bundle: .module), spokenValue: text
                )
                // Mic Mute keeps every level at 0.
                .disabled(microphone.isMicMuted)
                Text(verbatim: text).soundVolumeColumn().accessibilityHidden(true)
            }
        } else if microphone.current != nil {
            HStack(spacing: 8) {
                muteButton
                Text("This input's level is set on the device itself.", bundle: .module)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Mutes them all as the switch does, which VoiceOver has instead.
    private var muteButton: some View {
        SoundMuteButton(
            symbol: microphone.isMicMuted ? "mic.slash.fill" : "mic.fill", isActive: microphone.isMicMuted,
            label: Text(microphone.isMicMuted ? "Turn Off Mic Mute" : "Mic Mute", bundle: .module)
        ) { microphone.toggleMicMute() }
        .accessibilityHidden(true)
    }

    private var muteSwitch: some View {
        let isMuted = Binding(
            get: { microphone.isMicMuted },
            set: { if $0 != microphone.isMicMuted { microphone.toggleMicMute() } })
        return SwitchRow(Text("Mute every microphone", bundle: .module), isOn: isMuted)
    }

    /// Which microphone Gauge keeps to, with a way back to following macOS.
    @ViewBuilder private var preferredNote: some View {
        if microphone.isPreferredMissing {
            note(Text("Using the default until your chosen microphone is back.", bundle: .module))
        } else if let name = microphone.preferredName {
            note(Text("Gauge switches back to \(name) whenever macOS changes the microphone.", bundle: .module))
        }
    }

    private func note(_ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            text
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                microphone.select(nil)
            } label: {
                Text("Follow macOS", bundle: .module)
            }
            .buttonStyle(.link)
        }
        .font(.caption)
    }

    private static func list(_ names: [String]) -> String { names.formatted(.list(type: .and)) }

    private static func text(_ warning: MicMuteWarning) -> Text {
        switch warning {
        case .notMuted(let names):
            Text("Couldn't confirm that \(list(names)) went silent.", bundle: .module)
        case .notRestored(let names):
            Text(
                "Couldn't confirm that \(list(names)) came back as before. Check the level here.", bundle: .module)
        case .unreadable:
            Text("Couldn't read the microphones to confirm they're muted.", bundle: .module)
        }
    }
}
