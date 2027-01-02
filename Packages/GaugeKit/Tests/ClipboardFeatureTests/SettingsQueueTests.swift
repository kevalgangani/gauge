import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what the Settings pages do to the queue, in the whole tool. No window shows.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops, .timeLimit(.minutes(2))) struct SettingsQueueTests {
    /// Runs `body` with "a", "b" and so on in the queue.
    private func run(
        _ texts: String..., body: @MainActor (SettingsPages, PasteQueue) async throws -> Void
    ) async throws {
        try await SettingsPages.run { pages in
            // The cleaning after the start is done.
            await pages.harness.recorder.cleaning?.value
            let queue = try #require(pages.tool.queue)
            pages.harness.mac.front = 501
            pages.tool.isQueueOpen = true
            for text in texts { await pages.harness.copy(text) }
            try #require(queue.entries.map(\.clip.excerpt) == texts)
            try await body(pages, queue)
            pages.tool.isEnabled = false
        }
    }

    private func written(_ pages: SettingsPages) -> [String] {
        pages.harness.mac.written.map { $0.forms.first.flatMap { String(data: $0.data, encoding: .utf8) } ?? "" }
    }

    // MARK: How it pastes

    /// What is chosen on the page counts for the next press.
    @Test func whatIsPutBetweenItemsIsPutThere() async throws {
        try await run("a", "b") { pages, queue in
            for (separator, text) in [(Separator.comma, "a, b"), (.nothing, "ab")] {
                pages.settings.separator = separator
                let clips = queue.entries.map(\.clip)
                await queue.pasteAll()
                #expect(written(pages).last == text)
                queue.add(clips)
            }
        }
    }

    @Test func asPlainTextItLosesItsLook() async throws {
        try await run("a") { pages, queue in
            queue.clear()
            let rtf = ClipForm(type: "public.rtf", data: Data(#"{\rtf1 b}"#.utf8))
            let text = ClipForm(type: "public.utf8-plain-text", data: Data("b".utf8))
            var copied = Clips.text("b")
            copied.forms = [rtf, text]
            let clip = try await pages.harness.store.store.save(copied)
            let page = try pages.open("general")
            let row = try await page.control(.checkBox, "Always paste as plain text")
            for isPlain in [false, true] {
                if isPlain { row.press { pages.settings.plainText } }
                queue.add([clip])
                await queue.pasteNext()
                let types = try #require(pages.harness.mac.written.last).forms.map(\.type)
                #expect(types.contains("public.utf8-plain-text") && types.contains("public.rtf") != isPlain)
            }
        }
    }

    /// Both ways of pasting only copy then, and nothing says that a permission is missing.
    @Test(arguments: [true, false]) func turnedOffThereItOnlyCopies(isAllowed: Bool) async throws {
        try await run("a", "b", "c") { pages, queue in
            pages.harness.mac.hasAccessibility = isAllowed
            let page = try pages.open("general")
            #expect(try await page.says("When off, items are only copied."))
            try await page.control(.checkBox, "Paste into the app you're using").press { !pages.settings.pastes }
            await queue.pasteNext()
            #expect(written(pages) == ["a"])
            await queue.pasteAll()
            #expect(written(pages) == ["a", "b\nc"] && queue.entries.isEmpty)
            #expect(!pages.harness.mac.log.contains("press") && pages.notices == [.copied, .copied])
        }
    }

    /// Nobody needs to go to System Settings when the switch in Gauge is what prevents it.
    @Test func aMixNeedsNoPermissionWhilePastingIsOff() async throws {
        try await run("a") { pages, queue in
            pages.harness.mac.hasAccessibility = false
            pages.settings.pastes = false
            queue.add([try await pages.harness.store.store.save(StoreHarness.picture())])
            #expect(queue.refusal == .notTogether)
            await queue.pasteAll()
            #expect(pages.notices == [.notTogether] && queue.entries.count == 2)
            pages.settings.pastes = true
            pages.harness.mac.fire(2)
            #expect(queue.refusal == .needsAccessibility)
        }
    }

    // MARK: Who sees it

    @Test func itsWindowIsHiddenFromSharingWhileOpen() async throws {
        try await run("a") { pages, _ in
            #expect(await waitUntil { pages.tool.queueBox?.panel?.sharingType == NSWindow.SharingType.none })
            let page = try pages.open("privacy")
            let row = try await page.control(.checkBox, "Hide history from screen sharing and screenshots")
            for isHidden in [false, true] {
                row.press { pages.settings.hidesFromCapture == isHidden }
                let wanted = isHidden ? NSWindow.SharingType.none : .readOnly
                #expect(await waitUntil { pages.tool.queueBox?.panel?.sharingType == wanted })
            }
        }
    }

    // MARK: What goes from the history

    /// What stays in the history stays in the queue.
    @Test func clearedItemsLeaveIt() async throws {
        try await run("a", "pinned", "b", "kept") { pages, queue in
            let ids = queue.entries.map(\.clip.id)
            try await pages.store.setPinned(true, [ids[1]])
            _ = try await pages.store.addCollection("Work", .blue, with: [ids[3]])
            let page = try pages.open("general")
            #expect(try await page.says("2 items"))
            let button = try await page.control(.button, "Clear History…")
            await answer(try await page.window.laterSheet(openedBy: button), "Clear History", on: page)
            #expect(await waitUntil { queue.entries.map(\.clip.excerpt) == ["pinned", "kept"] })
            await queue.pasteNext()
            #expect(written(pages) == ["pinned"])
        }
    }

    /// Deleting the collection keeps its items, so they can still be pasted. They leave the queue when the history
    /// does no longer keep them.
    @Test func itemsOfADeletedCollectionStayUntilTheyAreDeleted() async throws {
        try await run("old", "pinned") { pages, queue in
            let ids = queue.entries.map(\.clip.id)
            try await pages.store.setPinned(true, [ids[1]])
            _ = try await pages.store.addCollection("Work", .blue, with: ids)
            pages.harness.store.wait(100 * 86_400)
            let page = try pages.open("collections")
            let button = try await page.control(.button, "Delete Work")
            let question = try await page.window.laterSheet(openedBy: button)
            await answer(question, "Delete Collection", on: page)
            #expect(try await eventually { try await pages.store.collections().isEmpty })
            await queue.refresh()
            #expect(queue.entries.map(\.clip.id) == ids)
            pages.harness.recorder.clean(mayRewrite: false)
            await pages.harness.recorder.cleaning?.value
            #expect(await waitUntil { queue.entries.map(\.clip.excerpt) == ["pinned"] })
        }
    }

    // MARK: On and off

    /// All of its parts begin and end together, more than once.
    @Test func allOfItGoesOnAndOffTogether() async throws {
        try await run("a") { pages, queue in
            let (tool, edge) = (pages.tool, pages.edge)
            let shortcut = try #require(tool.shortcuts.first { $0.id == Clipboard.pasteNextID })
            pages.settings.opensAtEdge = true
            tool.apply()
            for _ in 0..<2 {
                #expect(shortcut.isActive() && edge.isWatched && pages.harness.recorder.status == .saving)
                tool.panel?.open()
                tool.isEnabled = false
                #expect(queue.entries.isEmpty && !tool.isQueueOpen && tool.panel?.isOpen == false)
                #expect(!shortcut.isActive() && !edge.isWatched && pages.harness.recorder.status == .off)
                #expect(await waitUntil { tool.queueBox?.panel?.contentView == nil })
                // Off, the button opens nothing.
                tool.isQueueOpen = true
                await pages.harness.copy("off")
                #expect(!tool.isQueueOpen && queue.entries.isEmpty)
                tool.isEnabled = true
                tool.isQueueOpen = true
                await pages.harness.copy("again")
                #expect(queue.entries.map(\.clip.excerpt) == ["again"])
            }
        }
    }

    /// While the user is led to macOS's permission with the saving paused, a paste reads and saves nothing either.
    @Test func aPasteTakesNothingWhilePausedAndLed() async throws {
        try await run("a", "b", "c") { pages, queue in
            let (recorder, mac) = (pages.harness.recorder, pages.harness.mac)
            let reads = mac.reads.count
            recorder.isPaused = true
            mac.access = .denied
            pages.tool.access?.open()
            #expect(pages.tool.isSettingUp)
            mac.copy("private")
            await queue.pasteNext()
            mac.access = .allowed
            await recorder.check()
            #expect(recorder.status == .paused && !pages.tool.isSettingUp)
            for _ in 0..<2 {
                mac.copy("private too")
                await queue.pasteNext()
            }
            #expect(written(pages) == ["a", "b", "c"] && mac.reads.count == reads)
            let saved = try await pages.harness.list()
            #expect(!saved.contains { $0.hasPrefix("private") })
        }
    }
}
