import Foundation
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what the screen says when nothing could be pasted. Set GAUGE_RENDER_DIR to write the pictures there.
@MainActor
@Suite struct ClipboardNoticeTests {
    private func lines(_ notice: ClipboardNotice) -> [String] {
        [notice.title, notice.detail].compactMap { $0.map { String(localized: $0) } }
    }

    @Test func itSaysWhatToDo() {
        #expect(lines(.copied) == ["Copied. Press ⌘V to paste."])
        #expect(lines(.notTogether) == ["These can't be pasted together right now", "Paste them one at a time."])
        #expect(lines(.notCopiedTogether) == ["These can't be copied together", "Copy them one at a time."])
        #expect(lines(.hidden) == ["This item is hidden", "Choose Show Hidden Text first."])
        #expect(lines(.filesGone) == ["The files can't be found"])
        #expect(lines(.failed) == ["That couldn't be copied"])
        #expect(
            lines(.notCleared(.noRoom))
                == ["Your history couldn't be cleared", "Make room on your disk, then clear it again."])
        #expect(lines(.notCleared(.other)) == ["Your history couldn't be cleared", "Try again."])
    }

    /// By the name macOS has for the list, or nobody finds it there.
    @Test func itNamesTheListAsSystemSettingsDoes() {
        let list = String(localized: AccessibilityList.name)
        #expect(
            lines(.needsAccessibility)
                == ["Gauge can't paste these together yet", "Allow it in System Settings, under \(list)."])
    }

    @Test func pictures() async throws {
        let notices: [(ClipboardNotice, String)] = [
            (.copied, "copied"), (.needsAccessibility, "needs-accessibility"), (.notTogether, "not-together"),
            (.failed, "failed"), (.filesGone, "files-gone"), (.notCleared(.noRoom), "not-cleared"),
            (.notCleared(.other), "not-cleared-again"),
        ]
        for (notice, name) in notices {
            let view = ClipboardNoticeView(notice: notice).fixedSize().padding(20)
            try await WindowRenderer.write(view, named: "paste-\(name)", width: 480)
        }
    }
}
