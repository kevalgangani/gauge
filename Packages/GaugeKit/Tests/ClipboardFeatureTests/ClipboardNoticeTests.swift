import Foundation
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what the screen says when nothing could be pasted. Set GAUGE_RENDER_DIR to write the pictures there.
@MainActor
@Suite struct ClipboardNoticeTests {
    @Test func itSaysWhatToDo() {
        #expect(String(localized: ClipboardNotice.copied.title) == "Copied. Press ⌘V to paste.")
    }

    /// By the name macOS has for the list, or nobody finds it there.
    @Test func itNamesTheListAsSystemSettingsDoes() {
        let list = String(localized: AccessibilityList.name)
        #expect(String(localized: ClipboardNotice.needsAccessibility.title) == "Allow \(list) to paste these together")
    }

    @Test func pictures() async throws {
        for (notice, name) in [(ClipboardNotice.copied, "copied"), (.needsAccessibility, "needs-accessibility")] {
            let view = ClipboardNoticeView(notice: notice).fixedSize().padding(20)
            try await WindowRenderer.write(view, named: "paste-\(name)", width: 560)
        }
    }
}
