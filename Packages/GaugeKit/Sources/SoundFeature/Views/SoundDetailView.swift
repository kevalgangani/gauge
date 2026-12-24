import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Sound dropdown: the output in use and its volume, then the outputs to switch to.
struct SoundDetailView: View {
    enum TileKind: String, Equatable {
        case outputs, mixer, input, apps
    }

    let model: SoundModel
    let microphone: MicrophoneModel
    let appAudio: AppAudioModel
    let customization: DropdownCustomization?

    @Environment(\.isDropdownSummary) private var isSummary

    private var palette: DropdownPalette { customization?.palette ?? DropdownPalette() }

    var body: some View {
        DropdownContainer {
            DropdownHeader(title: SoundMonitor.displayName, value: headerValue)
        } content: {
            ForEach(
                DropdownSummary.tiles(
                    Self.visibleTiles(
                        hasApps: !(customization?.apps.isEmpty ?? true),
                        order: customization?.visibleSectionIDs ?? SoundDropdown.sections.map(\.id)),
                    isSummary: isSummary),
                id: \.self
            ) { tile in
                switch tile {
                case .outputs: SoundOutputsTile(model: model)
                case .mixer: SoundAppsTile(appAudio: appAudio, outputs: model.outputs)
                case .input: SoundMicrophoneTile(microphone: microphone)
                case .apps: DropdownAppsTile(bundleIDs: customization?.apps ?? [])
                }
            }
        }
        .environment(\.dropdownPalette, palette)
    }

    private var headerValue: String? {
        if model.isMuted { return String(localized: "Muted", bundle: .module) }
        return model.volume.map { Formatters.percent(Double($0)) }
    }

    /// The tiles in `order`, leaving out the apps row when it has no apps.
    static func visibleTiles(hasApps: Bool, order: [String]) -> [TileKind] {
        order.compactMap(TileKind.init(rawValue:)).filter { $0 != .apps || hasApps }
    }
}

/// A round button beside a slider: the speaker or microphone, which mutes. Filled red while
/// `isActive` (Mic Mute on).
struct SoundRoundButton: View {
    let symbol: String
    var isActive = false
    let label: Text
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isActive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: 28, height: 28)
                .background {
                    Circle().fill(
                        isActive
                            ? AnyShapeStyle(Color.red)
                            : AnyShapeStyle(.primary.opacity(isHovering ? 0.1 : 0)))
                }
                .contentTransition(.symbolEffect(.replace))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background { HoverTracker { hovering, _ in isHovering = hovering } }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The output: its volume (the speaker mutes), then the devices; the one in use is filled.
struct SoundOutputsTile: View {
    let model: SoundModel
    /// The slider's value while it is dragged, so the knob doesn't jump back between reads.
    @State private var dragged: Double?

    var body: some View {
        Tile(
            title: LocalizedStringResource("Output", bundle: .soundFeature),
            qualifier: model.isMuted ? String(localized: "Muted", bundle: .module) : nil
        ) {
            VStack(alignment: .leading, spacing: 10) {
                volume
                if model.outputs.isEmpty {
                    Text("No output devices.", bundle: .module).font(.callout).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(model.outputs) { device in
                            let isCurrent = device.uid == model.current?.uid
                            SoundDeviceRow(
                                device: device,
                                symbol: SoundRules.deviceSymbol(
                                    device, isHeadphones: isCurrent && model.isCurrentHeadphones),
                                isSelected: isCurrent
                            ) { model.select(device) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var volume: some View {
        if model.canSetVolume {
            HStack(spacing: 8) {
                SoundRoundButton(
                    symbol: SoundRules.speakerSymbol(volume: model.volume, isMuted: model.isMuted),
                    label: Text(model.isMuted ? "Unmute" : "Mute", bundle: .module)
                ) { model.toggleMute() }
                .disabled(!model.canMute)
                SoundSlider(
                    value: volumeBinding, isDimmed: model.isMuted, label: Text("Output volume", bundle: .module),
                    onEditingChanged: { editing in if !editing { dragged = nil } })
            }
        } else if model.current != nil {
            Text("This device's volume is set on the device itself.", bundle: .module)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var volumeBinding: Binding<Double> {
        Binding(
            get: { dragged ?? Double(model.volume ?? 0) },
            set: { value in
                dragged = value
                model.setVolume(Float(value))
            })
    }
}
