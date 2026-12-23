import SwiftUI

/// A volume slider of the dropdown: macOS's own, which the scroll wheel moves too. Grey while muted;
/// one that goes past 100% has a mark there, holds on to it and turns orange beyond it.
struct SoundSlider: View {
    /// The volume, 1 being 100%. Every step starts from what it says at that moment, so it has to read
    /// the model and not a value from when the view was drawn: the volume keys, another app and another
    /// output change it at any time, and a step from an old value is a jump.
    @Binding var volume: Double
    /// The loudest it goes.
    var maximum = 1.0
    var isMuted = false
    /// What VoiceOver calls it.
    let label: Text
    /// The volume as VoiceOver reads it.
    let spokenValue: String

    /// Where the knob is during a drag, so it doesn't jump back to what a driver rounds the volume to.
    /// Nil at any other time: a key or the wheel has no end that would clear it.
    @State private var dragged: Double?
    @State private var isDragging = false

    var body: some View {
        Slider(value: knob, in: 0...maximum) {
            label
        } onEditingChanged: { isEditing in
            isDragging = isEditing
            if !isEditing { dragged = nil }
        }
        .labelsHidden()
        .controlSize(.small)
        .tint(tint)
        .background { if maximum > 1 { mark } }
        .modifier(SliderScrolling(value: holding, range: 0...maximum))
        .accessibilityValue(Text(verbatim: spokenValue))
        .accessibilityAdjustableAction { direction in
            // macOS's own step is twice as long, 20% for an app.
            let step = maximum / 20
            switch direction {
            case .increment: holding.wrappedValue = min(volume + step, maximum)
            case .decrement: holding.wrappedValue = max(volume - step, 0)
            @unknown default: break
            }
        }
    }

    /// How near 100% a slider that goes past it stays there.
    static let hold = 0.04

    /// `volume`, or 100% when it is near, so it's easy to land exactly there.
    static func held(_ volume: Double) -> Double { abs(volume - 1) < hold ? 1 : volume }

    /// The volume, set so that it holds on to 100%.
    private var holding: Binding<Double> {
        Binding(get: { volume }, set: { volume = maximum > 1 ? Self.held($0) : $0 })
    }

    private var knob: Binding<Double> {
        Binding(
            get: { dragged ?? volume },
            set: { value in
                holding.wrappedValue = value
                if isDragging { dragged = maximum > 1 ? Self.held(value) : value }
            })
    }

    /// The accent colour unless there is something to say about the volume as it is.
    private var tint: Color? {
        if isMuted { return .gray }
        return AppAudioRules.isBoosted(volume) ? .orange : nil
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
