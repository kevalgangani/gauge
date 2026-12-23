import SwiftUI

/// A volume slider of the dropdown: macOS's own, which the scroll wheel moves too. Grey while muted;
/// one that goes past 100% has a mark there and turns orange beyond it.
struct SoundSlider: View {
    /// The volume as the device or the app has it, 1 being 100%.
    let value: Double
    /// The loudest it goes.
    var maximum = 1.0
    var isMuted = false
    /// What VoiceOver calls it.
    let label: Text
    /// The volume as VoiceOver reads it.
    let spokenValue: String
    /// Sets the volume, at every step of a drag.
    let onChange: (Double) -> Void

    /// The value while it is dragged, so the knob doesn't jump back to what a driver rounds it to.
    @State private var dragged: Double?

    var body: some View {
        Slider(value: binding, in: 0...maximum) {
            label
        } onEditingChanged: { isEditing in
            if !isEditing { dragged = nil }
        }
        .labelsHidden()
        .controlSize(.small)
        .tint(tint)
        .background { if maximum > 1 { mark } }
        .modifier(SliderScrolling(value: binding, range: 0...maximum) { dragged = nil })
        .accessibilityValue(Text(verbatim: spokenValue))
        .accessibilityAdjustableAction { direction in
            // macOS's own step is twice as long, 20% for an app.
            let step = maximum / 20
            switch direction {
            case .increment: onChange(min(value + step, maximum))
            case .decrement: onChange(max(value - step, 0))
            @unknown default: break
            }
        }
    }

    private var binding: Binding<Double> {
        Binding(
            get: { dragged ?? value },
            set: { value in
                dragged = value
                onChange(value)
            })
    }

    /// The accent colour unless there is something to say.
    private var tint: Color? {
        if isMuted { return .gray }
        return AppAudioRules.isBoosted(dragged ?? value) ? .orange : nil
    }

    /// Where 100% is, in the middle of a slider to 200%.
    private var mark: some View {
        Capsule().fill(.tertiary).frame(width: 2, height: 10)
    }
}

/// The button before a slider: the speaker or the microphone, which mutes. Filled red while
/// `isActive`.
struct SoundMuteButton: View {
    let symbol: String
    var isActive = false
    let label: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isActive ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: SoundDeviceRow.iconSize, height: SoundDeviceRow.iconSize)
                .background { if isActive { Circle().fill(.red) } }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .highlightsOnHover(cornerRadius: SoundDeviceRow.iconSize / 2)
        .help(label)
        .accessibilityLabel(label)
    }
}

extension View {
    /// Draws a volume at the end of its row, with room for the usual ones so the sliders line up.
    func soundVolumeColumn() -> some View {
        fontWeight(.semibold).monospacedDigit().fixedSize().frame(minWidth: 44, alignment: .trailing)
    }
}
