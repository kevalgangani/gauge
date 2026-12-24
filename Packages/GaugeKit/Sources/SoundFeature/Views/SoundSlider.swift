import SwiftUI

/// A volume slider of the dropdown: macOS's own, which the scroll wheel moves too. Grey while muted;
/// one that goes past 100% has a mark there, holds on to it and turns orange beyond it.
///
/// Whatever moves it goes through its ``SliderHand``.
struct SoundSlider: View {
    let level: SoundLevel
    /// The loudest it goes.
    var maximum = 1.0
    var isMuted = false
    /// What VoiceOver calls it.
    let label: Text
    /// The volume as VoiceOver reads it.
    let spokenValue: String

    @State private var hand = SliderHand()
    @Environment(\.layoutDirection) private var layoutDirection
    /// Where the knob is during a drag, so it doesn't jump back to what a driver rounds the volume to.
    /// Nil at any other time: a key or the wheel has no end that would clear it.
    @State private var dragged: Double?

    var body: some View {
        Slider(value: knob, in: 0...maximum) {
            label
        } onEditingChanged: { isEditing in
            if isEditing { hand.beginDrag(level) } else { endDrag() }
        }
        .labelsHidden()
        .controlSize(.small)
        .tint(tint)
        .background { if maximum > 1 { mark } }
        .onKeyPress(phases: [.down, .repeat], action: press)
        .modifier(SliderScrolling { hand.move(level, by: $0 * maximum, upTo: maximum) })
        .accessibilityValue(Text(verbatim: spokenValue))
        .accessibilityAdjustableAction { direction in
            // macOS's own step is twice as long, 20% for an app.
            let step = maximum / 20
            switch direction {
            case .increment: hand.move(level, by: step, upTo: maximum)
            case .decrement: hand.move(level, by: -step, upTo: maximum)
            @unknown default: break
            }
        }
        .onChange(of: level.volume()) { hand.notice(level) }
        .onAppear(perform: endDrag)
        .onDisappear {
            // It may still hear of the drag that was on it.
            hand.loseDrag()
            dragged = nil
        }
    }

    /// The arrow keys, with macOS's own step. The slider itself would count from the volume it drew last.
    private func press(_ key: KeyPress) -> KeyPress.Result {
        let isForward: Bool
        switch key.key {
        case .upArrow: isForward = true
        case .downArrow: isForward = false
        case .rightArrow: isForward = layoutDirection == .leftToRight
        case .leftArrow: isForward = layoutDirection == .rightToLeft
        default: return .ignored
        }
        hand.move(level, by: (isForward ? 1 : -1) * maximum / 10, upTo: maximum)
        return .handled
    }

    private func endDrag() {
        hand.endDrag()
        dragged = nil
    }

    private var knob: Binding<Double> {
        Binding(
            get: { dragged ?? level.volume() ?? 0 },
            set: { value in
                if hand.isDragging {
                    dragged = hand.dragged(level, to: value, upTo: maximum)
                } else {
                    hand.step(level, towards: value, upTo: maximum)
                }
            })
    }

    /// The accent colour unless there is something to say about the volume as it is.
    private var tint: Color? {
        if isMuted { return .gray }
        return AppAudioRules.isBoosted(level.volume() ?? 0) ? .orange : nil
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
    /// Draws a volume at the end of its row, with room for the usual ones so the sliders line up. A longer
    /// word, such as some languages have for "Muted", takes what it needs.
    func soundVolumeColumn() -> some View {
        fontWeight(.semibold).monospacedDigit().fixedSize().frame(minWidth: 44, alignment: .trailing)
            .fixedSize()
    }
}
