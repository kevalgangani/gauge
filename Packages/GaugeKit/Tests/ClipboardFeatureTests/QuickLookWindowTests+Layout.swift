import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// How a text is laid out in Quick Look. AppKit guesses how high it is as long as some of it isn't.
extension QuickLookWindowTests {
    private static let words = [
        ["river", "a", "harbor", "window,", "of", "considerable"], ["漢字", "かな", "文章です。", "長い文章がここに"],
        ["مرحبا", "بالعالم", "نص"],
    ]

    /// Paragraphs, which need more than the least height and less than the most.
    private static let texts = (0..<30).map { number in
        let words = words[number % 3]
        return (0..<(320 + number * 4)).map { words[($0 * 7 + number) % words.count] }.joined(separator: " ")
    }

    /// With "Show scroll bars: Always", a guess that is too high brings a bar for a text that fits, and it stays.
    @Test func aTextThatFitsIsLaidOutAtOnce() async throws {
        try await PanelHarness.run { harness async throws in
            for text in Self.texts { try await harness.store.save(text) }
            try await harness.open()
            let look = QuickLook(model: harness.model, pictures: Thumbnails(store: harness.store.store))
            let visible = CGRect(x: 0, y: 0, width: 1_440, height: 1_200)
            var guessed: [Int] = []
            for (index, clip) in harness.model.clips.enumerated() {
                let (window, panel) = (QuickLookWindow(look), ClipPanel())
                look.show(clip)
                window.show(over: panel, in: visible, isStill: true) { $0.addChildWindow($1, ordered: .above) }
                // The text comes once the window is there, which has its size for it a moment later.
                #expect(
                    await waitUntil {
                        window.panel.contentView?.first(NSTextView.self) != nil && window.panel.frame.width >= 680
                    })
                try #require(window.panel.frame.height > 240 && window.panel.frame.height < 700, "\(index)")
                let view = try #require(window.panel.contentView?.first(NSTextView.self))
                let layout = try #require(view.layoutManager)
                if layout.firstUnlaidCharacterIndex() < view.string.utf16.count { guessed.append(index) }
                window.close()
                look.close()
            }
            #expect(guessed.isEmpty, "\(guessed.count) of \(Self.texts.count): \(guessed)")
        }
    }

    // MARK: Many flags

    /// AppKit's way to measure a text takes eight times as long for twice as many of them in a line.
    @Test func manyFlagsAreMeasuredInTimeThatGrowsWithTheirNumber() {
        for lines in [1, 4] {
            expectLinearTime(small: 300, large: 1_200) { count in
                let line = String(repeating: "🇮🇳", count: count)
                let text = Array(repeating: line, count: lines).joined(separator: "\n")
                _ = QuickLookSize.size(for: .text(text, isWhole: true), within: CGSize(width: 1_000, height: 800))
            }
        }
    }

    /// The queue opens and closes beside it, and the screen changes: its text is still the same.
    @Test func aTextIsMeasuredOnce() async throws {
        try await PanelHarness.run { harness async throws in
            for text in ["a", "b"] { try await harness.store.save(text) }
            try await harness.open()
            let look = QuickLook(model: harness.model, pictures: Thumbnails(store: harness.store.store))
            var measured: [String] = []
            let window = QuickLookWindow(look) { text in
                measured.append(text)
                return QuickLookSize.height(of: text)
            }
            let visible = CGRect(x: 0, y: 0, width: 1_440, height: 1_200)
            look.show(try #require(harness.model.clips.first))
            window.show(over: ClipPanel(), in: visible, isStill: true) { $0.addChildWindow($1, ordered: .above) }
            #expect(await waitUntil { measured == ["b"] })
            for _ in 0..<3 {
                window.queueMoved()
                window.move(in: visible.insetBy(dx: 10, dy: 0))
            }
            #expect(measured == ["b"])
            look.show(try #require(harness.model.clips.last))
            #expect(await waitUntil { measured == ["b", "a"] })
            window.close()
            look.close()
        }
    }
}
