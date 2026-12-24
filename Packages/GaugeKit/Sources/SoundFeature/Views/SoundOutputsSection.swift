import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The first section: the volume of the output in use, with the speaker that mutes it, then the
/// outputs to switch to.
struct SoundOutputsSection: View {
    let model: SoundModel
    @Environment(\.macKind) private var mac

    var body: some View {
        Tile(title: nil) {
            VStack(alignment: .leading, spacing: 4) {
                volume
                if model.isUnreadable {
                    // Nobody knows then whether there are any.
                    SpokenValue(nil).foregroundStyle(.secondary)
                } else if model.hasRead, model.outputs.isEmpty {
                    DropdownNote(Text("No output devices.", bundle: .module))
                }
                ForEach(model.outputs) { device in
                    SoundDeviceRow(
                        device, among: model.outputs, symbol: model.symbol(for: device, on: mac),
                        isSelected: device.uid == model.current?.uid
                    ) { model.select(device) }
                }
            }
        }
    }

    @ViewBuilder private var volume: some View {
        if model.canSetVolume {
            SoundVolumeRow(
                label: Text("Output volume", bundle: .module),
                level: model.level, isMuted: model.isMuted
            ) {
                SoundMuteButton(
                    symbol: SoundRules.speakerSymbol(volume: model.volume, isMuted: model.isMuted),
                    label: Text(model.isMuted ? "Unmute" : "Mute", bundle: .module)
                ) { model.toggleMute() }
                .disabled(!model.canMute)
            }
        } else if model.current != nil {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                DropdownNote(Text("This device's volume is set on the device itself.", bundle: .module))
                if model.isMuted {
                    Spacer(minLength: 0)
                    Text(verbatim: SoundText.muted).soundVolumeColumn()
                }
            }
        }
    }
}

extension SoundModel {
    /// The volume of the output in use.
    var level: SoundLevel {
        SoundLevel(
            id: { self.current?.uid }, volume: { self.volume.map(Double.init) }, refresh: { self.refresh() },
            set: { self.setVolume(Float($0)) })
    }

    /// The symbol of an output, the same wherever it is listed. Only of the one in use is it known
    /// whether it is headphones.
    func symbol(for device: AudioDevice, on mac: MacKind?) -> String {
        SoundRules.deviceSymbol(device, isHeadphones: isCurrentHeadphones && device.uid == current?.uid, mac: mac)
    }
}
