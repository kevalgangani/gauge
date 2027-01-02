import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins the notice on the screen after Mic Mute was turned on or off: it says "muted" only when that is
/// true, and names the person's own shortcut.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct MicMuteNoticeTests {
    /// The shortcut a person has set, who may record another one meanwhile.
    private final class Shortcut {
        var text: String?
        init(_ text: String?) { self.text = text }
    }

    // MARK: What it says

    @Test func mutedItSaysSoWithTheShortcutThatIsSetNow() {
        let sound = SampleSound()
        let shortcut = Shortcut("⌃⌥M")
        var asked: [String] = []
        sound.monitor.setShortcutTexts { id in
            asked.append(id)
            return shortcut.text
        }
        sound.monitor.toggleMicMute()
        #expect(sound.notices == [MicMuteNotice(state: .muted, shortcut: "⌃⌥M")])
        sound.monitor.toggleMicMute()
        #expect(sound.notices.last == MicMuteNotice(state: .off, shortcut: nil))
        // Recorded anew, or cleared.
        shortcut.text = "F5"
        sound.monitor.toggleMicMute()
        #expect(sound.notices.last?.shortcut == "F5")
        sound.monitor.toggleMicMute()
        shortcut.text = nil
        sound.monitor.toggleMicMute()
        #expect(sound.notices.last == MicMuteNotice(state: .muted, shortcut: nil))
        #expect(Set(asked) == ["sound.micMute"])
    }

    /// A driver that takes the change and ignores it, one without any control, and a list that can't be
    /// read: nobody may rely on being silent then.
    @Test(arguments: ["refuses", "no controls", "unreadable", "none"])
    func whatIsNotSilentIsNotCalledMuted(problem: String) {
        let sound = SampleSound { hardware, _ in
            switch problem {
            case "refuses": hardware.refusingInputs = [13]
            case "no controls": hardware.inputs.append(SampleSound.input(14, "Webcam", .usb))
            case "unreadable": hardware.listFails = true
            default: hardware.inputs = []
            }
        }
        sound.monitor.toggleMicMute()
        #expect(sound.notices == [MicMuteNotice(state: .on, shortcut: nil)])
    }

    private func texts(_ state: MicMuteNotice.State, _ shortcut: String?) async throws -> [String] {
        let view = HostedView(MicMuteNoticeView(notice: MicMuteNotice(state: state, shortcut: shortcut)), width: 400)
        return try await view.elements().map(\.spoken)
    }

    @Test func theWordsAreTheBoards() async throws {
        #expect(try await texts(.muted, "⌃⌥M") == ["Microphones muted", "⌃⌥M to unmute"])
        #expect(try await texts(.muted, nil) == ["Microphones muted"])
        #expect(try await texts(.on, "⌃⌥M") == ["Mic Mute On", "⌃⌥M to unmute"])
        #expect(try await texts(.off, nil) == ["Mic Mute Off"])
    }

    /// At launch nobody has just pressed anything. So it stays longer, and without keys it says where.
    @Test func atLaunchItSaysHowToEndIt() async throws {
        func reminder(_ shortcut: String?) -> MicMuteNotice {
            MicMuteNotice(state: .muted, shortcut: shortcut, isReminder: true)
        }
        func texts(_ notice: MicMuteNotice) async throws -> [String] {
            try await HostedView(MicMuteNoticeView(notice: notice), width: 400).elements().map(\.spoken)
        }
        #expect(try await texts(reminder("⌃⌥M")) == ["Microphones muted", "⌃⌥M to unmute"])
        #expect(try await texts(reminder(nil)) == ["Microphones muted", "Unmute in Gauge, under Sound"])
        #expect(reminder(nil).duration == 4 && reminder("⌃⌥M").duration == 4)
        #expect(MicMuteNotice(state: .muted, shortcut: nil).duration == 1.3)
    }

    // MARK: For VoiceOver

    @Test func voiceOverSaysWhatItSays() {
        #expect(MicMuteNotice(state: .muted, shortcut: "⌃⌥M").spoken?.text == "Microphones muted. ⌃⌥M to unmute")
        #expect(MicMuteNotice(state: .off, shortcut: nil).spoken?.text == "Mic Mute Off")
        #expect(
            MicMuteNotice(state: .on, shortcut: nil, isReminder: true).spoken?.text
                == "Mic Mute On. Unmute in Gauge, under Sound")
    }

    @Test func onlyTheReminderWaits() {
        #expect(MicMuteNotice(state: .muted, shortcut: nil, isReminder: true).spoken?.waits == true)
        #expect(MicMuteNotice(state: .muted, shortcut: nil).spoken?.waits == false)
    }

    /// VoiceOver says a switch's new value itself. Which microphone isn't silent, it doesn't tell.
    @Test(arguments: [true, false]) func whatTheSwitchSaysIsntSaidAgain(_ isSilent: Bool) async throws {
        let sound = SampleSound { hardware, _ in if !isSilent { hardware.refusingInputs = [13] } }
        let view = HostedView(SoundMicrophoneSection(microphone: sound.monitor.microphone))
        for isOn in [true, false] {
            try #require(try await view.elements().first { $0.label == "Mute every microphone" }).press()
            #expect(await waitUntil { sound.monitor.microphone.isMicMuted == isOn })
            let warning = isSilent || !isOn ? nil : "Couldn't confirm that AirPods Pro went silent."
            #expect(sound.notices.last?.spoken?.text == warning)
        }
        #expect(sound.notices.count == 2)
        // The shortcut has no value to say.
        sound.monitor.toggleMicMute()
        #expect(sound.notices.last?.spoken != nil)
    }

    // MARK: How it looks

    private func size(_ notice: MicMuteNotice) -> CGSize {
        NSHostingView(rootView: MicMuteNoticeView(notice: notice)).fittingSize
    }

    /// As on the board: 240 by 64 points. A longer text makes it wider and is never cut.
    @Test func itIsAsWideAsItsWords() {
        #expect(size(MicMuteNotice(state: .muted, shortcut: "⌃⌥M")) == CGSize(width: 240, height: 64))
        #expect(size(MicMuteNotice(state: .off, shortcut: nil)) == CGSize(width: 240, height: 64))
        let long = String(repeating: "⌃⌥⇧⌘ Umschalttaste ", count: 3)
        #expect(size(MicMuteNotice(state: .muted, shortcut: long)).width > 380)
    }

    /// The share of red in the round symbol's place, at the leading edge.
    private func red(_ state: MicMuteNotice.State, _ direction: LayoutDirection = .leftToRight) throws -> Double {
        let view = MicMuteNoticeView(notice: MicMuteNotice(state: state, shortcut: nil))
            .environment(\.layoutDirection, direction)
        let image = try #require(ViewRenderer.image(of: view, width: 240, isDark: false))
        let columns = direction == .leftToRight ? 14..<52 : 188..<226
        let reds = image.colors(columns: columns).filter { color in
            guard let color, color.alphaComponent > 0.9 else { return false }
            return color.redComponent > color.greenComponent + 0.4 && color.redComponent > color.blueComponent + 0.4
        }
        return Double(reds.count) / Double(image.colors(columns: columns).count)
    }

    @Test func theSymbolIsRedOnlyWhileMicMuteIsOn() throws {
        #expect(try red(.muted) > 0.3)
        #expect(try red(.on) > 0.3)
        #expect(try red(.off) == 0)
        // Mirrored for languages written from right to left.
        #expect(try red(.muted, .rightToLeft) > 0.3)
    }

    // MARK: The panel

    @Test func itNeverTakesFocusOrClicks() {
        let panel = NoticePanel.makePanel()
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.isVisible)
    }

    /// In every space, and over an app that fills the screen, as in a call.
    @Test func itShowsOverFullScreenApps() {
        #expect(NoticePanel.makePanel().collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
    }
}
