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
                if model.hasRead, model.outputs.isEmpty {
                    Text("No output devices.", bundle: .module).foregroundStyle(.secondary)
                }
                ForEach(model.outputs) { device in
                    SoundDeviceRow(
                        device, symbol: model.symbol(for: device, on: mac), isSelected: device.uid == model.current?.uid
                    ) { model.select(device) }
                }
            }
        }
    }

    @ViewBuilder private var volume: some View {
        if model.canSetVolume {
            let volume = Double(model.volume ?? 0)
            let text = model.isMuted ? SoundText.muted : Formatters.percent(volume)
            HStack(spacing: 8) {
                SoundMuteButton(
                    symbol: SoundRules.speakerSymbol(volume: model.volume, isMuted: model.isMuted),
                    label: Text(model.isMuted ? "Unmute" : "Mute", bundle: .module)
                ) { model.toggleMute() }
                .disabled(!model.canMute)
                SoundSlider(
                    volume: Binding(get: { Double(model.volume ?? 0) }, set: { model.setVolume(Float($0)) }),
                    isMuted: model.isMuted, label: Text("Output volume", bundle: .module), spokenValue: text)
                Text(verbatim: text).soundVolumeColumn().accessibilityHidden(true)
            }
        } else if model.current != nil {
            Text("This device's volume is set on the device itself.", bundle: .module)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension SoundModel {
    /// The symbol of an output, the same wherever it is listed. Only of the one in use is it known
    /// whether it is headphones.
    func symbol(for device: AudioDevice, on mac: MacKind?) -> String {
        SoundRules.deviceSymbol(device, isHeadphones: isCurrentHeadphones && device.uid == current?.uid, mac: mac)
    }
}
