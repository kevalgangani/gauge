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
        #expect(lines(.diskIsSilent) == ["The disk with these files doesn't respond"])
        #expect(lines(.filesLeftOut) == ["Some files were left out", "Their disk doesn't respond."])
        #expect(lines(.copiedInPart) == ["Copied. Press ⌘V to paste.", "Some files were left out."])
        #expect(lines(.lookingForFiles) == ["Looking for the files…", "Their disk is slow."])
        #expect(lines(.lookingForText) == ["Looking for the text…"])
        #expect(lines(.notPasted) == ["Nothing was pasted"])
        #expect(lines(.restNotPasted) == ["Some items weren't pasted"])
        #expect(lines(.failed) == ["That couldn't be copied"])
        #expect(
            lines(.notCleared(.noRoom))
                == ["Your history couldn't be cleared", "Make room on your disk, then clear the history again."])
        #expect(lines(.notCleared(.other)) == ["Your history couldn't be cleared", "Try again."])
    }

    /// The same words. None of them is from what was copied.
    @Test func voiceOverSaysBothLines() {
        #expect(ClipboardNotice.copied.spoken.text == "Copied. Press ⌘V to paste.")
        #expect(ClipboardNotice.copiedInPart.spoken.text == "Copied. Press ⌘V to paste. Some files were left out.")
        #expect(ClipboardNotice.hidden.spoken.text == "This item is hidden. Choose Show Hidden Text first.")
        #expect(ClipboardNotice.lookingForFiles.spoken.waits && ClipboardNotice.lookingForText.spoken.waits)
        #expect(!ClipboardNotice.failed.spoken.waits)
    }

    /// It is taken away when the files are found.
    @Test func itStaysWhileFilesAreLookedFor() {
        #expect(ClipboardNotice.lookingForFiles.duration == nil && ClipboardNotice.copiedInPart.duration == 4)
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
            (.failed, "failed"), (.filesGone, "files-gone"), (.diskIsSilent, "disk-silent"),
            (.filesLeftOut, "files-left-out"), (.copiedInPart, "copied-in-part"),
            (.lookingForFiles, "looking-for-files"), (.lookingForText, "looking-for-text"),
            (.notPasted, "not-pasted"),
            (.restNotPasted, "rest-not-pasted"),
            (.notCleared(.noRoom), "not-cleared"),
            (.notCleared(.other), "not-cleared-again"),
        ]
        for (notice, name) in notices {
            let view = ClipboardNoticeView(notice: notice).fixedSize().padding(20)
            try await WindowRenderer.write(view, named: "paste-\(name)", width: 720)
        }
    }
}
