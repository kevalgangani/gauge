import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// How a text is laid out in Quick Look. AppKit guesses how high it is as long as some of it isn't.
extension QuickLookWindowTests {
    private static let words = [
        ["river", "a", "harbor", "window,", "of", "considerable"], ["漢字", "かな", "文章です。", "長い文章がここに"],
        ["مرحبا", "بالعالم", "نص"], ["नदी", "के", "किनारे", "पुरानी", "चक्की", "है।"],
        ["ஆற்றின்", "கரையில்", "பழைய", "ஆலை", "உள்ளது."], ["แม่น้ำไหลผ่าน", "โรงสีเก่า", "ริมทาง"],
    ]

    /// Paragraphs, which need more than the least height and less than the most.
    private static let texts = (0..<36).map { number in
        let words = words[number % words.count]
        return (0..<(320 + number * 4)).map { words[($0 * 7 + number) % words.count] }.joined(separator: " ")
    }

    /// With "Show scroll bars: Always", a guess that is too high brings a bar for a text that fits, and it stays.
    @Test func aTextThatFitsIsLaidOutAtOnce() async throws {
        try await PanelHarness.run { harness async throws in
            for text in Self.texts { try await harness.store.save(text) }
            try await harness.open()
            let look = QuickLook(model: harness.model, pictures: Thumbnails(store: harness.store.store))
            let visible = CGRect(x: 0, y: 0, width: 1_440, height: 2_400)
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
                try #require(window.panel.frame.height > 240 && window.panel.frame.height < 1_500, "\(index)")
                let view = try #require(window.panel.contentView?.first(NSTextView.self))
                let layout = try #require(view.layoutManager)
                if layout.firstUnlaidCharacterIndex() < view.string.utf16.count { guessed.append(index) }
                window.close()
                look.close()
            }
            #expect(guessed.isEmpty, "\(guessed.count) of \(Self.texts.count): \(guessed)")
        }
    }

    /// Of every script, from one line to many, and with many flags.
    private static let scripts: [String] = {
        var texts = [String(repeating: "🇮🇳", count: 700), "👩‍👩‍👧‍👦 a\n" + String(repeating: "é漢🇫🇷 ", count: 200)]
        for words in words {
            for count in [1, 5, 40, 90, 200] {
                texts.append((0..<count).map { words[$0 % words.count] }.joined(separator: " "))
            }
            let line = words.joined(separator: " ")
            for count in [3, 9, 14] { texts.append(Array(repeating: line, count: count).joined(separator: "\n")) }
            texts.append(words.joined(separator: "\n") + "\n\n")
            texts.append("  {\n" + words.joined(separator: ";\n") + ";\n}\n")
        }
        return texts
    }()

    /// Whatever the setting for scroll bars is, none comes for a text that is no higher than the screen allows.
    @Test(arguments: [NSScroller.Style.overlay, .legacy])
    func everyScriptHasRoomForItsLines(_ bars: NSScroller.Style) throws {
        for text in Self.scripts {
            let most = CGSize(width: 1_200, height: 4_000)
            let size = QuickLookSize.size(for: .text(text, isWhole: true), within: most, bars: bars)
            let plain = PlainText(text: text, label: "", isCode: CardText.looksLikeCode(text))
            let host = NSHostingView(rootView: plain)
            host.sizingOptions = []
            host.frame.size = CGSize(width: size.width, height: size.height - QuickLookSize.bar)
            host.layoutSubtreeIfNeeded()
            let view = try #require(host.first(NSTextView.self))
            let scroll = try #require(view.enclosingScrollView)
            scroll.scrollerStyle = bars
            scroll.tile()
            let (layout, container) = (try #require(view.layoutManager), try #require(view.textContainer))
            layout.ensureLayout(for: container)
            let needed = layout.usedRect(for: container).height + 2 * view.textContainerInset.height
            let room = scroll.contentView.frame.height
            #expect(needed <= room, "\(text.prefix(20)) \(text.count): \(needed) in \(room)")
            // And hardly more than that, above the least height. Beside no bar the lines are a little wider, and can
            // be one less.
            let spare: CGFloat = bars == .legacy ? 30 : 10
            #expect(room - needed < spare || size.height == 240, "\(text.prefix(20)) \(text.count): \(needed), \(room)")
        }
    }

    // MARK: While the next one is read

    /// It stays as large as it is, and is still beside the queue and on the screen.
    @Test func itKeepsItsSizeWhileTheNextOneIsRead() async throws {
        try await PanelHarness.run { harness async throws in
            for text in ["b", String(repeating: "a\n", count: 20)] { try await harness.store.save(text) }
            try await harness.open()
            let look = QuickLook(model: harness.model, pictures: Thumbnails(store: harness.store.store))
            let (window, panel) = (QuickLookWindow(look), ClipPanel())
            let visible = CGRect(x: 0, y: 0, width: 1_440, height: 1_200)
            look.show(try #require(harness.model.clips.first))
            window.show(over: panel, in: visible, isStill: true) { $0.addChildWindow($1, ordered: .above) }
            #expect(await waitUntil { window.panel.frame.height > 340 })
            let size = window.panel.frame.size
            let busy = await harness.keepStoreBusy()
            look.show(try #require(harness.model.clips.last))
            try #require(look.content == .loading)
            let queue = QueuePanel.frame(height: 400, in: visible)
            window.queuePlace = { queue }
            window.placeAnew()
            #expect(window.panel.frame.size == size && !window.panel.frame.intersects(queue))
            // Smaller only where there is no room for it, and then as large as before.
            for width in [1_440.0, 800, 1_440] {
                let screen = CGRect(x: 1_440, y: 100, width: width, height: 1_000)
                window.queuePlace = { nil }
                window.move(in: screen)
                let frame = window.panel.frame
                // A screen with one pixel to the point has no halves.
                #expect(screen.contains(frame) && abs(frame.midX - screen.midX) <= 0.5)
                #expect(frame.size == CGSize(width: min(size.width, width * 0.8), height: size.height))
            }
            harness.store.letGo()
            try await busy.value
            #expect(await waitUntil { look.content == .text("b", isWhole: true) && window.panel.frame.height == 240 })
            window.close()
            look.close()
        }
    }

    /// The queue is moved a little past the middle meanwhile, and the other side has more room then.
    @Test func itStaysOnItsSideOfTheQueueWhileTheNextOneIsRead() async throws {
        try await PanelHarness.run { harness async throws in
            for text in ["b", String(repeating: "a\n", count: 20)] { try await harness.store.save(text) }
            try await harness.open()
            let look = QuickLook(model: harness.model, pictures: Thumbnails(store: harness.store.store))
            let (window, panel) = (QuickLookWindow(look), ClipPanel())
            look.show(try #require(harness.model.clips.first))
            #expect(await waitUntil { look.content != .loading })
            var queue = CGRect(x: 470, y: 400, width: 300, height: 400)
            window.queuePlace = { queue }
            window.show(over: panel, in: CGRect(x: 0, y: 0, width: 1_200, height: 1_200), isStill: true) {
                $0.addChildWindow($1, ordered: .above)
            }
            let size = window.panel.frame.size
            #expect(window.panel.frame.maxX == 460 && size.width == 446)
            let busy = await harness.keepStoreBusy()
            look.show(try #require(harness.model.clips.last))
            try #require(look.content == .loading)
            // To the left there are 421 pt now, and to the right 431.
            queue.origin.x = 445
            window.placeAnew()
            #expect(window.panel.frame.maxX == 435)
            #expect(window.panel.frame.size == CGSize(width: 421, height: size.height))
            // And back.
            queue.origin.x = 470
            window.placeAnew()
            #expect(window.panel.frame.size == size)
            // Far enough for it to go to the other side, as large as it is.
            queue.origin.x = 420
            window.placeAnew()
            #expect(window.panel.frame.minX == 730 && window.panel.frame.size == size)
            harness.store.letGo()
            try await busy.value
            window.close()
            look.close()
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

    /// A character can have many parts, and then ten thousand of them would keep Gauge busy for a second.
    @Test(arguments: ["a" + String(repeating: "\u{301}", count: 20) + " ", "ទន្លេហូរកាត់ភូមិចាស់"])
    func noTextTakesMuchLongerThanOthers(_ unit: String) {
        let text = Array(repeating: String(repeating: unit, count: 50), count: 400).joined(separator: "\n")
        let most = (text as NSString).rangeOfComposedCharacterSequence(at: 10_000).location
        let start = (text as NSString).substring(to: most)
        #expect(QuickLookSize.isMeasured(start) && !QuickLookSize.isMeasured(text))
        var (short, long) = (Duration.seconds(100), Duration.seconds(100))
        for _ in 0..<10 {
            short = min(short, processorTime { _ = QuickLookSize.height(of: start) })
            long = min(long, processorTime { _ = QuickLookSize.height(of: text) })
            if long < short * 3 { break }
        }
        #expect(long < short * 3, "\(long), \(short)")
    }

    /// It was laid out once already, to measure it, and has a scroll bar in any case. Of the last one the part that is
    /// measured would fit, and the rest is long.
    @Test(arguments: [
        ("river harbor\n", 200, false), ("river harbor\n", 5, true),
        (String(repeating: "a" + String(repeating: "\u{301}", count: 20), count: 50) + "\n", 200, false),
    ])
    func aTextThatDoesntFitIsntLaidOutToItsEnd(_ line: String, _ lines: Int, _ isLaidOut: Bool) async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: String(repeating: line, count: lines))
            let look = QuickLook(model: harness.model, pictures: Thumbnails(store: harness.store.store))
            look.show(try #require(harness.model.clips.first))
            #expect(await waitUntil { if case .text = look.content { true } else { false } })
            let (window, panel) = (QuickLookWindow(look), ClipPanel())
            window.show(over: panel, in: CGRect(x: 0, y: 0, width: 1_440, height: 900), isStill: true) {
                $0.addChildWindow($1, ordered: .above)
            }
            let view = try #require(window.panel.contentView.flatMap(QuickLookWindow.text))
            let layout = try #require(view.layoutManager)
            #expect((layout.firstUnlaidCharacterIndex() >= view.string.utf16.count) == isLaidOut)
            window.close()
            look.close()
        }
    }

    /// The setting can change while it is open, as when a mouse is connected.
    @Test func itMakesRoomForScrollBarsThatAreShownFromNowOn() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let look = QuickLook(model: harness.model, pictures: Thumbnails(store: harness.store.store))
            var bars = NSScroller.Style.overlay
            let (window, panel) = (QuickLookWindow(look), ClipPanel())
            window.bars = { bars }
            look.show(try #require(harness.model.clips.first))
            window.show(over: panel, in: CGRect(x: 0, y: 0, width: 1_440, height: 1_200), isStill: true) {
                $0.addChildWindow($1, ordered: .above)
            }
            #expect(await waitUntil { window.panel.frame.width == 680 })
            bars = .legacy
            NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
            let side = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            #expect(await waitUntil { window.panel.frame.width == 680 + side })
            window.close()
            look.close()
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
            let (panel, visible) = (ClipPanel(), CGRect(x: 0, y: 0, width: 1_440, height: 1_200))
            look.show(try #require(harness.model.clips.first))
            window.show(over: panel, in: visible, isStill: true) { $0.addChildWindow($1, ordered: .above) }
            #expect(await waitUntil { measured == ["b"] })
            try #require(window.panel.parent === panel)
            for _ in 0..<3 {
                window.placeAnew()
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
