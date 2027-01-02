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
                if microphone.isUnreadable {
                    // Nobody knows then whether there are any.
                    SpokenValue(nil).foregroundStyle(.secondary)
                } else if microphone.hasRead, microphone.inputs.isEmpty {
                    DropdownNote(Text("No input devices.", bundle: .module))
                }
                ForEach(microphone.inputs) { device in
                    SoundDeviceRow(
                        device, among: microphone.inputs, symbol: SoundRules.inputSymbol(device),
                        isSelected: device.uid == microphone.current?.uid
                    ) { microphone.select(device) }
                }
                preferredNote
            }
            muteSwitch
            if let warning = microphone.warning { WarningLabel(Text(verbatim: warning.text)) }
        }
    }

    @ViewBuilder private var level: some View {
        if microphone.canSetVolume {
            SoundVolumeRow(
                label: Text("Input volume", bundle: .module),
                level: level(of: microphone),
                // Not every driver does what Mic Mute asks.
                isMuted: microphone.isMicMuted && microphone.isCurrentSilent,
                // Mic Mute keeps every level at 0.
                isLocked: microphone.isMicMuted
            ) { muteButton }
        } else if microphone.current != nil {
            HStack(spacing: 8) {
                muteButton
                DropdownNote(Text("This input's volume is set on the device itself.", bundle: .module))
            }
        }
    }

    private func level(of microphone: MicrophoneModel) -> SoundLevel {
        SoundLevel(
            id: { microphone.current?.uid }, volume: { microphone.volume.map(Double.init) },
            refresh: { microphone.refresh() }, set: { microphone.setVolume(Float($0)) })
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
            set: { if $0 != microphone.isMicMuted { microphone.switchMicMute() } })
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
            DropdownNote(text)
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
}

extension MicMuteWarning {
    /// What the dropdown says of it, and VoiceOver.
    var text: String {
        switch self {
        case .notMuted(let names):
            String(localized: "Couldn't confirm that \(Self.list(names)) went silent.", bundle: .module)
        case .notRestored(let names):
            String(
                localized: """
                    Couldn't confirm that the input volume of \(Self.list(names)) is back to what it was. Check it \
                    here.
                    """, bundle: .module)
        case .unreadable:
            String(localized: "Couldn't read the microphones to confirm they're muted.", bundle: .module)
        }
    }

    private static func list(_ names: [String]) -> String { names.formatted(.list(type: .and)) }
}
