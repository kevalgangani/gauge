import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@MainActor
@Suite(.showsNothing) struct NoticePanelTests {
    /// A panel that nobody sees.
    private func unseen(_ panel: NoticePanel) -> NoticePanel {
        panel.order = { _ in }
        return panel
    }

    /// A notice can go before its time.
    @Test func aHiddenNoticeFades() {
        let panel = unseen(NoticePanel { _ in })
        panel.hide()
        #expect(panel.panel == nil)
        panel.show(Text(verbatim: "Notice"), for: 60, saying: Spoken("Notice"))
        #expect(panel.panel?.alphaValue == 1)
        #expect(panel.panel?.animator().alphaValue == 1)
        panel.hide()
        // Where the fade is going. The screen draws it, and a Mac that is locked or in a data centre may not.
        #expect(panel.panel?.animator().alphaValue == 0)
        panel.panel?.close()
    }

    /// One that stays leaves the usual place to the notices of other tools, which come and go meanwhile.
    @Test func aLastingNoticeCoversNoOther() {
        let (size, screen) = (CGSize(width: 260, height: 64), CGRect(x: 100, y: 50, width: 1_280, height: 700))
        let usual = CGRect(origin: NoticePanel.origin(of: size, on: screen, isLasting: false), size: size)
        let lasting = CGRect(origin: NoticePanel.origin(of: size, on: screen, isLasting: true), size: size)
        #expect(usual.origin == CGPoint(x: 610, y: 148))
        #expect(lasting.minX == usual.minX && lasting.minY >= usual.maxY + 8 && screen.contains(lasting))
    }

    /// Over a panel that is above menus, if it is for one.
    @Test(arguments: [NSWindow.Level.statusBar, .popUpMenu])
    func itFloatsWhereItIsTold(_ level: NSWindow.Level) {
        let panel = unseen(NoticePanel(level: level) { _ in })
        panel.show(Text(verbatim: "Notice"), for: 60, saying: Spoken("Notice"))
        #expect(panel.panel?.level == level)
        panel.panel?.close()
    }

    // MARK: For VoiceOver

    /// It never gets the focus, so nobody would hear of it otherwise.
    @Test func eachNoticeIsSaidOnce() {
        var said: [String] = []
        let panel = unseen(NoticePanel { said.append($0.text) })
        defer { panel.panel?.close() }
        func show(_ text: String, for duration: TimeInterval?) {
            panel.show(Text(verbatim: text), for: duration, saying: Spoken(text))
        }
        show("Copied", for: 60)
        #expect(said == ["Copied"])
        // The user did it again.
        show("Copied", for: 60)
        #expect(said == ["Copied", "Copied"])
        // One that stays is the same one until it goes.
        for _ in 0..<3 { show("Looking", for: nil) }
        #expect(said.dropFirst(2) == ["Looking"])
        panel.hide()
        show("Looking", for: nil)
        show("Copied", for: 60)
        show("Looking", for: nil)
        #expect(said.dropFirst(3) == ["Looking", "Copied", "Looking"])
        // VoiceOver says it in another way already.
        panel.show(Text(verbatim: "On"), for: 60, saying: nil)
        #expect(said.count == 6)
    }

    @Test(arguments: [
        ("Nothing was pasted", nil, "Nothing was pasted"),
        ("It is hidden", "Show it first.", "It is hidden. Show it first."),
        ("Press the keys.", "Some are missing.", "Press the keys. Some are missing."),
        ("Reading…", "Wait.", "Reading… Wait."),
    ]) func bothLinesAreSaid(_ title: String, _ detail: String?, _ text: String) {
        #expect(Spoken(title, detail).text == text)
    }

    /// Who is told that something goes on can hear what VoiceOver says to its end, and who did something learns at once
    /// what came of it.
    @Test func onlyWhatInformsWaits() {
        #expect(Spoken("a", waits: true).announcement.accessibilitySpeechAnnouncementPriority == .low)
        #expect(Spoken("a").announcement.accessibilitySpeechAnnouncementPriority == .default)
    }
}
