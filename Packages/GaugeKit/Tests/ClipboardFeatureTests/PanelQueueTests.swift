import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins how the panel's window and the queue work together, in the whole tool as the app makes it. No window shows.
@MainActor
@Suite(.serialized, .survivesRunLoopStops) struct PanelQueueTests {
    /// The tool on a made-up Mac, with its own panel.
    @MainActor private struct Harness {
        let window: WindowHarness
        let tool: Clipboard
        let panel: ClipPanelController
        let queue: PasteQueue
        let reading: MadeUpReading

        var model: PanelModel { panel.model }
        var store: StoreHarness { window.harness.store }

        func open(with texts: String...) async throws {
            for text in texts {
                store.wait(1)
                try await store.save(text)
            }
            panel.open()
            try #require(await waitUntil { model.hasLoaded })
        }

        func id(_ text: String) throws -> Int64 { try #require(model.clips.first { $0.excerpt == text }).id }
        func elements() async throws -> [AccessibilityElement] {
            try await HostedView.elements(in: try #require(panel.panel?.contentView)) { !$0.isEmpty }
        }
    }

    private func run(_ body: @MainActor (Harness) async throws -> Void) async throws {
        try await WindowHarness.run { window async throws in
            let (panel, reading) = (window.harness, MadeUpReading())
            let tool = Clipboard(
                settings: panel.settings, recorder: panel.recorder, store: panel.store.store,
                paster: panel.model.paster, desktop: window.desktop, queueDesktop: MadeUpDesktop().desktop,
                // So no picture is read by itself.
                isLowPower: { true },
                temporaryFolder: panel.store.parent.appending(path: "Temporary", directoryHint: .isDirectory),
                helper: PictureHelper(program: nil), readText: { _ in "read by itself" },
                readTextNow: { try await reading.read($0) })
            panel.settings.isEnabled = true
            tool.apply()
            try await body(
                Harness(
                    window: window, tool: tool, panel: try #require(tool.panel), queue: try #require(tool.queue),
                    reading: reading))
            panel.store.letGo()
            tool.isEnabled = false
            await tool.imageText?.flush()
            await panel.recorder.cleaning?.value
        }
    }

    // MARK: The button

    /// What the button for the queue says.
    private func button(_ harness: Harness) async throws -> AccessibilityElement {
        try #require(try await harness.elements().first { $0.label.hasPrefix("Queue") })
    }

    @Test func theButtonSaysHowManyThereAre() async throws {
        try await run { harness in
            try await harness.open(with: "a", "b")
            #expect(try await button(harness).label == "Queue")
            for (text, name) in [("a", "Queue, 1 item"), ("b", "Queue, 2 items")] {
                await harness.model.perform(.addToQueue, on: [try harness.id(text)])
                let content = try #require(harness.panel.panel?.contentView)
                let found = try await HostedView.elements(in: content) { $0.contains { $0.label == name } }
                #expect(found.contains { $0.label == name })
            }
            // Also while the box is closed.
            harness.tool.isQueueOpen = false
            #expect(try await button(harness).label == "Queue, 2 items")
            harness.queue.clear()
            let content = try #require(harness.panel.panel?.contentView)
            let found = try await HostedView.elements(in: content) { $0.contains { $0.label == "Queue" } }
            #expect(found.contains { $0.label == "Queue" })
        }
    }

    @Test func theButtonOpensTheBoxAndThePanelStays() async throws {
        try await run { harness in
            try await harness.open(with: "a")
            let takings = harness.window.keyTakings
            try await button(harness).press { harness.queue.isOpen }
            #expect(harness.queue.isOpen && harness.panel.isOpen)
            #expect(await waitUntil { harness.tool.queueBox?.panel?.contentView != nil })
            for _ in 0..<50 { await Task.yield() }
            #expect(harness.panel.isOpen && harness.window.keyTakings == takings)
            #expect(harness.tool.queueBox?.panel?.canBecomeKey == false)
            try await button(harness).press { !harness.queue.isOpen }
            #expect(!harness.queue.isOpen && harness.panel.isOpen)
        }
    }

    /// Something is typed in a dialog then.
    @Test func openingItLeavesADialogAlone() async throws {
        try await run { harness in
            try await harness.open(with: "a")
            await harness.model.perform(.rename)
            let form = try #require(harness.model.form)
            @MainActor func isInField() -> Bool {
                let editor = harness.panel.panel?.firstResponder as? NSText
                return editor != nil && !(editor?.delegate is NSSearchField)
            }
            #expect(await waitUntil { isInField() })
            try harness.panel.panel?.sendEvent(#require(key("M", kVK_ANSI_M)))
            #expect(await waitUntil { form.name == "M" })
            let takings = harness.window.keyTakings
            harness.tool.isQueueOpen = true
            #expect(await waitUntil { harness.tool.queueBox?.panel?.contentView != nil })
            for _ in 0..<50 { await Task.yield() }
            #expect(harness.panel.isOpen && harness.model.form === form && form.name == "M" && isInField())
            #expect(harness.window.keyTakings == takings)
            try harness.panel.panel?.sendEvent(#require(key("x", kVK_ANSI_X)))
            #expect(await waitUntil { form.name == "Mx" })
        }
    }

    private func key(_ characters: String, _ code: Int) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))
    }

    // MARK: Items that are changed in a dialog

    private func titles(_ harness: Harness) -> [String] { harness.queue.entries.map { QueueRow.title(of: $0.clip) } }

    @Test func whatADialogChangesShowsInTheQueueAndIsPasted() async throws {
        try await run { harness in
            try await harness.open(with: "a", "b", "c", "d")
            let model = harness.model
            for text in ["a", "b", "c", "d"] { await model.perform(.addToQueue, on: [try harness.id(text)]) }
            #expect(titles(harness) == ["a", "b", "c", "d"])
            await model.perform(.edit, on: [try harness.id("a")])
            #expect(await waitUntil { model.form?.text == "a" })
            model.form?.text = "edited"
            model.form?.confirm()
            #expect(await waitUntil { self.titles(harness).first == "edited" && model.dialog == nil })
            await model.perform(.rename, on: [try harness.id("b")])
            model.form?.name = "Mine"
            model.form?.confirm()
            #expect(await waitUntil { self.titles(harness) == ["edited", "Mine", "c", "d"] && model.dialog == nil })
            await model.perform(.delete, on: [try harness.id("c"), try harness.id("d")])
            model.form?.confirm()
            #expect(await waitUntil { self.titles(harness) == ["edited", "Mine"] && model.dialog == nil })
            await harness.queue.pasteNext()
            await harness.queue.pasteNext()
            #expect(harness.window.harness.written == ["edited", "b"] && harness.queue.entries.isEmpty)
        }
    }

    /// Its name isn't a secret: the card shows it too.
    @Test func aHiddenItemHasItsName() async throws {
        try await run { harness in
            harness.store.wait(1)
            try await harness.store.save("hunter2", isSecret: true)
            try await harness.open(with: "a")
            let id = try #require(harness.model.clips.last).id
            await harness.model.perform(.addToQueue, on: [id])
            #expect(titles(harness) == ["Hidden item"])
            try await harness.store.store.rename(id, to: "Mail")
            #expect(await waitUntil { self.titles(harness) == ["Mail"] })
            #expect(harness.queue.entries.first?.clip.excerpt == "")
        }
    }

    // MARK: The text of a picture

    /// Nobody has looked at it yet, as while the Mac saves power, or with that turned off.
    @Test(arguments: [true, false]) func theTextOfAPictureIsReadWhenItIsAskedFor(isKept: Bool) async throws {
        try await run { harness in
            harness.window.harness.settings.readsImages = isKept
            await harness.tool.imageText?.wake()
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.texts = ["found"]
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.window.harness.written == ["found"])
            await harness.tool.imageText?.wake()
            #expect(try await harness.store.store.clip(id)?.imageText == (isKept ? "found" : nil))
            #expect(harness.model.problem == nil)
        }
    }

    /// The setting says that no text is kept then.
    @Test func turnedOffMeanwhileNoTextIsKept() async throws {
        try await run { harness in
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            let settings = harness.window.harness.settings
            harness.reading.whileReading = { settings.readsImages = false }
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.window.harness.written == ["words"])
            await harness.tool.imageText?.wake()
            #expect(try await harness.store.store.clip(id)?.imageText == nil)
        }
    }

    @Test func aPictureWithoutTextSaysSo() async throws {
        try await run { harness in
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.texts = [""]
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.window.harness.written.isEmpty && harness.model.problem == .action)
        }
    }

    /// It was deleted while it was read.
    @Test func theTextOfADeletedPictureIsNotCopied() async throws {
        try await run { harness in
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.whileReading = { try? await harness.store.store.delete([id]) }
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.reading.given.count == 1 && harness.window.harness.written.isEmpty)
            #expect(harness.model.problem == .action)
        }
    }

    /// Gauge doesn't wait for it when it quits.
    @Test func quittingEndsTheReading() async throws {
        try await run { harness in
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.isSlow = true
            let copying = Task { await harness.model.perform(.copyImageText, on: [id]) }
            #expect(await waitUntil { harness.reading.running == 1 })
            await harness.tool.flush()
            #expect(harness.reading.running == 0 && harness.reading.stopped == 1)
            await copying.value
            #expect(harness.window.harness.written.isEmpty)
        }
    }

    /// As for files that are looked for: after half a second, until it is done.
    @Test(arguments: [true, false]) func aReadingThatTakesAWhileSaysSo(isSlow: Bool) async throws {
        try await run { harness in
            let (mac, requests) = (harness.window.harness.mac, harness.window.harness.requests)
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            var (waits, isOver) = (0, false)
            mac.whileWaiting = { duration in
                guard duration == FileLookup.quietTime else { return }
                waits += 1
                while !isOver, !Task.isCancelled { await Task.yield() }
            }
            harness.reading.isSlow = true
            let copying = Task { await harness.model.perform(.copyImageText, on: [id]) }
            #expect(await waitUntil { harness.reading.running == 1 && waits == 1 })
            #expect(!requests.saysItLooks)
            if isSlow {
                isOver = true
                #expect(await waitUntil { requests.lasting == .lookingForText })
            }
            harness.reading.isSlow = false
            await copying.value
            #expect(harness.window.harness.written == ["words"] && !requests.saysItLooks)
            #expect(requests.searches == (isSlow ? 1 : 0) && requests.notices.isEmpty)
        }
    }

    /// Whoever was told to wait learns that nothing came of it: something else was copied, or there is no text and the
    /// panel, which would say it, is closed.
    @Test(arguments: [true, false]) func theEndOfALongReadingIsSaid(isCopy: Bool) async throws {
        try await run { harness in
            let requests = harness.window.harness.requests
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.isSlow = true
            harness.reading.texts = [isCopy ? "words" : ""]
            let copying = Task { await harness.model.perform(.copyImageText, on: [id]) }
            #expect(await waitUntil { harness.reading.running == 1 && requests.saysItLooks })
            if isCopy { harness.window.harness.mac.copy("new") } else { harness.panel.close() }
            harness.reading.isSlow = false
            await copying.value
            #expect(harness.window.harness.written.isEmpty && requests.notices == [.failed] && !requests.saysItLooks)
        }
    }
}
