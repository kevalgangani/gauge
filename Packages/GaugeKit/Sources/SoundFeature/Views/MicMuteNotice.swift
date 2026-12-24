import SwiftUI

/// What the screen says for a moment after Mic Mute was turned on or off.
struct MicMuteNotice: Equatable {
    enum State {
        /// Mic Mute is on, and every microphone reads as silent.
        case muted
        /// Mic Mute is on, but not every microphone is known to be silent.
        case on  // swiftlint:disable:this identifier_name
        /// Mic Mute is off.
        case off
    }

    let state: State
    /// The keys that turn it off again, as text; nil without any.
    let shortcut: String?
    /// Whether it is shown at launch, where nobody has just turned Mic Mute on.
    var isReminder = false

    /// How long it stays before fading, in seconds.
    var duration: TimeInterval { isReminder ? 4 : 1.3 }

    /// The first line.
    var title: Text {
        switch state {
        case .muted: Text("Microphones muted", bundle: .module)
        case .on: Text("Mic Mute On", bundle: .module)
        case .off: Text("Mic Mute Off", bundle: .module)
        }
    }

    /// The second line: how to end Mic Mute. Without a shortcut only somebody who hasn't just turned it on
    /// needs to know where.
    var hint: Text? {
        if let shortcut { return Text("\(shortcut) to unmute", bundle: .module) }
        return isReminder ? Text("Unmute in Gauge, under Sound", bundle: .module) : nil
    }
}

/// Draws a ``MicMuteNotice``: a capsule with the microphone in a circle, red while Mic Mute is on.
struct MicMuteNoticeView: View {
    let notice: MicMuteNotice

    var body: some View {
        HStack(spacing: 12) {
            symbol
            VStack(alignment: .leading, spacing: 1) {
                notice.title.font(.system(size: 13, weight: .semibold))
                notice.hint?.font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.leading, 13)
        .padding(.trailing, 22)
        .frame(minWidth: 240, minHeight: 64, alignment: .leading)
        // Round ends: the border of a continuous capsule has a stray line beyond each of them.
        .background(.regularMaterial, in: .capsule(style: .circular))
        .overlay { Capsule(style: .circular).strokeBorder(.separator) }
    }

    private var symbol: some View {
        let isOn = notice.state != .off
        return Image(systemName: isOn ? "mic.slash.fill" : "mic.fill")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            // Odd, as the symbol's own height is.
            .frame(width: 39, height: 39)
            .background(isOn ? AnyShapeStyle(.red) : AnyShapeStyle(.quaternary), in: .circle)
            .accessibilityHidden(true)
    }
}
