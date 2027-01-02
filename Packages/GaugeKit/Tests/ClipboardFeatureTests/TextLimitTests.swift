import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that a text that would keep Gauge busy for seconds isn't edited, and that none is ever cut.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct TextLimitTests {
    typealias Harness = WindowHarness

    nonisolated private static let line = "The path follows the river to the old mill.\n"

    /// `unit` again and again, `count` characters of UTF-16.
    nonisolated private static func text(_ unit: String, _ count: Int) -> String {
        String(repeating: unit, count: count / unit.utf16.count)
    }

    // MARK: What is too long

    /// The limits were measured: a key takes less than a tenth of a second up to them.
    @Test(arguments: [
        ("x", 30_000, false), ("x", 30_001, true), ("水", 30_000, false), ("水", 30_001, true),
        // Scripts whose letters join, or whose words have no space between them, take longer.
        ("ن", 7_500, false), ("ن", 7_501, true), ("न", 7_501, true), ("ก", 5_000, false), ("ก", 5_001, true),
        // A place for a tab is looked up, and accents of their own are put on the letter before.
        ("\t", 7_500, false), ("\t", 7_501, true), ("\u{301}", 7_500, false), ("\u{36F}", 7_501, true),
        ("👍", 15_004, true), ("x\n", 5_000_000, false), ("x\n", 5_000_002, true), ("x\r\n", 300_000, false),
        ("x\u{2029}", 300_000, false), ("x\u{2028}", 300_000, true), ("水\n", 5_000_002, true),
    ]) func aTextIsTooLong(_ unit: String, _ count: Int, _ isTooLong: Bool) {
        #expect(TextLimit.isTooLong(Self.text(unit, count)) == isTooLong)
    }

    @Test func theLargestTextIsCheckedInNoTime() {
        let text = Self.text(Self.line, 48_000_000)
        let time = ContinuousClock().measure { #expect(TextLimit.isTooLong(text)) }
        #expect(time < .milliseconds(50))
    }

    /// Only the line that changes is looked at.
    @Test func aChangeIsCheckedWithItsLine() {
        let half = Self.text("x", 15_000)
        let text = "a\n\(half)\(half)\nb" as NSString
        let middle = NSRange(location: 2 + 15_000, length: 0)
        #expect(!TextLimit.fits("x", in: text, at: middle))
        #expect(TextLimit.fits("x", in: text, at: NSRange(location: 0, length: 0)))
        #expect(TextLimit.fits("x", in: text, at: NSRange(location: 2, length: 1)))
        #expect(TextLimit.fits("x\nx", in: text, at: middle))
        #expect(!TextLimit.fits("\n\(half)\(half)x\n", in: text, at: middle))
        // It is joined to the next one.
        #expect(!TextLimit.fits("", in: text, at: NSRange(location: 1, length: 1)))
    }

    // MARK: The editor

    /// Opens the editor for the newest item, and gives its view once it has the keyboard.
    private func edit(_ harness: Harness) async throws -> (form: DialogForm, view: NSTextView) {
        await harness.model.perform(.edit)
        let form = try #require(harness.model.form)
        try #require(await waitUntil { form.text != nil && harness.controller.panel?.firstResponder is NSTextView })
        return (form, try #require(harness.panel.firstResponder as? NSTextView))
    }

    @Test(arguments: [("x", 2_000_000), ("\t", 7_600), ("\t", 14_900), (line, 5_100_000)])
    func aTextThatIsTooLongIsntEdited(_ unit: String, _ count: Int) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: Self.text(unit, count), "a")
            harness.model.move(1)
            await harness.model.perform(.edit)
            #expect(harness.model.dialog == nil && harness.model.problem == .tooLong)
            let said = try #require(PanelMessage.forLine(of: harness.model))
            #expect(String(localized: said.title) == "This text is too long to edit here.")
            // It is there as it was, and the next one can be edited.
            #expect(harness.model.clips.last?.byteCount == Self.text(unit, count).utf8.count)
            harness.model.move(-1)
            #expect(try await edit(harness).form.text == "a" && harness.model.problem == nil)
        }
    }

    /// At its end too: what was typed is compared with what was there.
    @Test func aKeyInTheLongestTextsTakesLittle() async throws {
        for text in [Self.text(Self.line, 4_900_000), Self.text("x", 29_900)] {
            try await Harness.run { harness async throws in
                try await harness.open(with: text)
                let (form, view) = try await edit(harness)
                let content = try #require(harness.panel.contentView)
                for isAtEnd in [false, true] {
                    let place = isAtEnd ? view.string.utf16.count : 0
                    view.setSelectedRange(NSRange(location: place, length: 0))
                    var times: [Duration] = []
                    for _ in 0..<5 {
                        let time = try ContinuousClock().measure {
                            try harness.press("y", kVK_ANSI_Y)
                            content.layoutSubtreeIfNeeded()
                        }
                        times.append(time)
                        await Task.yield()
                    }
                    // Other tests may run meanwhile.
                    #expect(try #require(times.min()) < .milliseconds(200), "\(times)")
                }
                #expect(form.text == "yyyyy\(text)yyyyy")
            }
        }
    }

    @Test func aPasteThatIsTooLongIsRefused() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let (form, view) = try await edit(harness)
            let end = NSRange(location: 1, length: 0)
            view.insertText(Self.text("x", 40_000), replacementRange: end)
            #expect(view.string == "a" && form.text == "a" && form.hint == .tooLong && form.canConfirm)
            #expect(String(localized: try #require(form.hint).text) == "This text is too long to edit here.")
            view.insertText(Self.text(Self.line, 5_200_000), replacementRange: end)
            #expect(view.string == "a")
            // The next key is taken, and nothing is said any more.
            view.insertText("b", replacementRange: end)
            #expect(form.text == "ab" && form.hint == nil)
        }
    }

    /// The window stays, and would keep what was typed for as long as Gauge runs.
    @Test func undoingGoesWithTheEditor() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let (form, view) = try await edit(harness)
            try harness.press("b", kVK_ANSI_B)
            weak let undo = view.undoManager
            #expect(undo?.canUndo == true && form.text == "ba")
            #expect(try harness.panel.undoManager !== undo && harness.panel.undoManager?.canUndo != true)
            undo?.undo()
            #expect(form.text == "a")
            try harness.press("c", kVK_ANSI_C)
            form.cancel()
            #expect(await waitUntil { !(harness.controller.panel?.firstResponder === view) })
            #expect(try harness.panel.undoManager?.canUndo != true)
        }
    }

    // MARK: Quick Look

    @Test func quickLookShowsTheBeginningOfALongLine() async throws {
        let (text, isWhole) = await TextLimit.beginning(of: "a\n" + Self.text("x", 2_000_000) + "\nb", most: 200_000)
        #expect(text == "a\n" + Self.text("x", 30_000) && !isWhole)
        let short = await TextLimit.beginning(of: "a\nb", most: 200_000)
        #expect(short.text == "a\nb" && short.isWhole)
        #expect(await TextLimit.beginning(of: "a\nb", most: 2).text == "a\n")
    }
}
