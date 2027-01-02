import GaugeUI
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
    /// Whether the user turned the switch in the dropdown, whose new value VoiceOver says itself.
    var isFromSwitch = false
    /// What the dropdown warns of, if it was the switch.
    var warning: MicMuteWarning?

    /// How long it stays before fading, in seconds.
    var duration: TimeInterval { isReminder ? 4 : 1.3 }

    /// The first line.
    var title: String {
        switch state {
        case .muted: String(localized: "Microphones muted", bundle: .module)
        case .on: String(localized: "Mic Mute On", bundle: .module)
        case .off: String(localized: "Mic Mute Off", bundle: .module)
        }
    }

    /// The second line: how to end Mic Mute. Without a shortcut only somebody who hasn't just turned it on
    /// needs to know where.
    var hint: String? {
        if let shortcut { return String(localized: "\(shortcut) to unmute", bundle: .module) }
        return isReminder ? String(localized: "Unmute in Gauge, under Sound", bundle: .module) : nil
    }

    /// Both lines, for VoiceOver. After the switch it is only what that doesn't say, as that a microphone isn't silent;
    /// nil when there is nothing.
    var spoken: Spoken? { isFromSwitch ? warning.map { Spoken($0.text) } : Spoken(title, hint, waits: isReminder) }
}

/// Draws a ``MicMuteNotice``: a capsule with the microphone in a circle, red while Mic Mute is on.
struct MicMuteNoticeView: View {
    let notice: MicMuteNotice

    var body: some View {
        let isOn = notice.state != .off
        NoticeCapsule(
            symbolName: isOn ? "mic.slash.fill" : "mic.fill", title: Text(verbatim: notice.title),
            detail: notice.hint.map { Text(verbatim: $0) },
            accent: isOn ? .red : nil)
    }
}
