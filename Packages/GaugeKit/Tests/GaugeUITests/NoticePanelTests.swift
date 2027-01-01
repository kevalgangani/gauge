import SwiftUI
import Testing

@testable import GaugeUI

@MainActor
@Suite struct NoticePanelTests {
    /// A notice can go before its time.
    @Test func aHiddenNoticeFades() {
        let panel = NoticePanel()
        panel.hide()
        #expect(panel.panel == nil)
        panel.show(Text(verbatim: "Notice"), for: 60)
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
        let panel = NoticePanel(level: level)
        panel.show(Text(verbatim: "Notice"), for: 60)
        #expect(panel.panel?.level == level)
        panel.panel?.close()
    }
}
