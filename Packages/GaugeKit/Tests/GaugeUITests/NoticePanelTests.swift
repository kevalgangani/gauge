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
}
