import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@MainActor
@Suite struct NoticePanelTests {
    /// A notice can go before its time.
    @Test func aHiddenNoticeFades() async {
        let panel = NoticePanel()
        panel.hide()
        #expect(panel.panel == nil)
        panel.show(Text(verbatim: "Notice"), for: 60)
        #expect(panel.panel?.alphaValue == 1)
        panel.hide()
        #expect(await waitUntil { panel.panel?.alphaValue == 0 })
        panel.panel?.close()
    }
}
