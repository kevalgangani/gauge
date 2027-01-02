import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what the question before a collection is deleted says about the items that go soon after.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops, .serialized, .timeLimit(.minutes(2))) struct CollectionDeletionTests {
    private func says(_ text: String, in window: NSWindow) -> Bool {
        AccessibilityElement(of: window).all.contains { $0.spoken.contains(text) }
    }

    /// They have their old date, and the next cleaning takes them.
    @Test(arguments: KeepTime.allCases) func theQuestionCountsWhatGoesSoon(time: KeepTime) async throws {
        try await SettingsPages.run { pages in
            pages.settings.keepsFor = time
            let store = pages.harness.store
            var ids: [Int64] = []
            for text in ["a", "b", "pinned"] { ids.append(try await store.save(text).id) }
            try await pages.store.setPinned(true, [ids[2]])
            _ = try await pages.store.addCollection("Work", .blue, with: ids)
            _ = try await pages.store.addCollection("Home", .red, with: [try await store.save("other").id])
            store.wait(100 * 86_400)
            let page = try pages.open("collections")
            let delete = try await page.control(.button, "Delete Work")
            let question = try await page.window.laterSheet(openedBy: delete)
            let length = ["1 day", "1 week", "1 month", "3 months"]
            let index = try #require(KeepTime.allCases.firstIndex(of: time))
            if time == .forever {
                #expect(await waitUntil { says("No items will be deleted right away.", in: question) })
                #expect(!says("older than", in: question))
                #expect(says("The oldest ones are deleted when the history takes more than 500 MB.", in: question))
            } else {
                #expect(says("Items older than \(length[index]) are deleted", in: question))
                #expect(
                    await waitUntil {
                        says("2 items in History will be deleted soon. You can't undo this.", in: question)
                    })
            }
            await answer(question, "Delete Collection", on: page)
            #expect(try await eventually { try await pages.store.collections().count == 1 })
            pages.harness.recorder.clean(mayRewrite: false)
            await pages.harness.recorder.cleaning?.value
            let left = time == .forever ? ["pinned", "b", "a"] : ["pinned"]
            #expect(try await pages.harness.list() == ["other"] + left)
        }
    }

    /// Saves one item for each of `texts`, each as large as `megabytes`.
    private func save(_ texts: [String], megabytes: Int, _ pages: SettingsPages) async throws -> [Int64] {
        // The one after the start would take what is too much, before it is in a collection.
        await pages.harness.recorder.cleaning?.value
        var ids: [Int64] = []
        for text in texts { ids.append(try await pages.harness.store.save(text).id) }
        try pages.harness.store.database().execute("UPDATE clips SET byteCount = \(megabytes)000000")
        return ids
    }

    /// The items of the collection count toward the limit then, and the oldest of all go.
    @Test func othersGoTooWhenItIsTooMuch() async throws {
        try await SettingsPages.run { pages in
            let ids = try await save(["a", "b", "c", "d", "e"], megabytes: 150, pages)
            let work = try await pages.store.addCollection("Work", .blue, with: Array(ids.dropFirst(2)))
            #expect(try await pages.harness.recorder.countLost(without: work.id) == 2)
            let page = try pages.open("collections")
            let delete = try await page.control(.button, "Delete Work")
            let question = try await page.window.laterSheet(openedBy: delete)
            #expect(
                await waitUntil { says("2 items in History will be deleted soon. You can't undo this.", in: question) })
            await answer(question, "Delete Collection", on: page)
            #expect(try await eventually { try await pages.store.collections().isEmpty })
            pages.harness.recorder.clean(mayRewrite: false)
            await pages.harness.recorder.cleaning?.value
            #expect(try await pages.harness.list() == ["e", "d", "c"])
        }
    }

    /// What goes anyway isn't the collection's doing. Nor is a pinned item, which stays.
    @Test func onlyWhatItsDeletionCostsIsCounted() async throws {
        try await SettingsPages.run { pages in
            pages.settings.keepsFor = .forever
            let ids = try await save(["a", "b", "c", "d", "e", "f"], megabytes: 150, pages)
            let work = try await pages.store.addCollection("Work", .blue, with: [ids[0], ids[5]])
            // Of b, c, d and e the limit takes b already. Without the collection a and c go too.
            #expect(try await pages.harness.recorder.countLost(without: work.id) == 2)
            try await pages.store.setPinned(true, [ids[5]])
            #expect(try await pages.harness.recorder.countLost(without: work.id) == 1)
        }
    }

    /// Nothing else says that the button was pressed.
    @Test func theQuestionWaitsForNoRewrite() async throws {
        try await SettingsPages.run { pages in
            let store = pages.harness.store
            _ = try await pages.store.addCollection("Work", .blue, with: [try await store.save("kept").id])
            let gone = try await store.save("gone").id
            let page = try pages.open("collections")
            let delete = try await page.control(.button, "Delete Work")
            let isHeld = await store.holdRewrite(after: 1)
            try await pages.store.delete([gone])
            store.wait(7_200)
            pages.harness.recorder.clean(mayRewrite: true)
            #expect(await waitUntil { isHeld() })
            let start = ContinuousClock.now
            let question = try await page.window.laterSheet(openedBy: delete)
            #expect(ContinuousClock.now - start < .seconds(5))
            await answer(question, "Cancel", on: page)
        }
    }

    /// Where the buttons of `question` are on the screen, with their titles.
    private func buttons(of question: NSWindow) throws -> [String: CGRect] {
        func all(in view: NSView) -> [NSButton] {
            (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(all)
        }
        let buttons = all(in: try #require(question.contentView))
        let found = Dictionary(
            uniqueKeysWithValues: buttons.map { ($0.title, question.convertToScreen($0.convert($0.bounds, to: nil))) })
        try #require(Set(found.keys) == ["Delete Collection", "Cancel"])
        return found
    }

    /// Whatever the line says, also in a language that needs many more words for it, all of it can be read.
    @Test(arguments: KeepTime.allCases, [1, 4]) func theLineHasRoomForAnyText(time: KeepTime, longer: Int) throws {
        let samples = LostItems.samples.map { String(repeating: $0.text + " ", count: longer) }
        let question = CollectionAlert(
            name: "Work", consequence: time.consequence(limit: .gb5), lost: .counting, samples: samples)
        let window = question.alert.window
        let line = try #require(question.alert.accessoryView as? NSTextField)
        for text in samples {
            let needed = line.cell.map { cell in
                let (before, bounds) = (line.stringValue, CGRect(x: 0, y: 0, width: line.bounds.width, height: 10_000))
                defer { line.stringValue = before }
                line.stringValue = text
                return cell.cellSize(forBounds: bounds).height
            }
            #expect(try #require(needed) <= line.bounds.height, "\(text)")
        }
        let (first, frame) = (try buttons(of: window), window.frame)
        for lost in LostItems.samples + [.counting] {
            question.show(lost)
            question.alert.layout()
            #expect(line.stringValue == lost.text)
            #expect(try buttons(of: window) == first, "\(lost.text)")
            #expect(window.frame == frame, "\(lost.text)")
        }
    }

    /// Old items come into the collection from another one, and leave it again. The number follows. Nothing moves: a
    /// click that was meant for Cancel would delete the collection.
    @Test(arguments: KeepTime.allCases) func theNumberFollowsAndNothingMoves(time: KeepTime) async throws {
        try await SettingsPages.run { pages in
            pages.settings.keepsFor = time
            let old = try await save(["a", "b"], megabytes: time == .forever ? 600 : 1, pages)
            let work = try await pages.store.addCollection("Work", .blue)
            let home = try await pages.store.addCollection("Home", .red, with: old)
            pages.harness.store.wait(100 * 86_400)
            let page = try pages.open("collections")
            let delete = try await page.control(.button, "Delete Work")
            let question = try await page.window.laterSheet(openedBy: delete)
            let (first, frame) = (try buttons(of: question), question.frame)
            @MainActor func settles(on text: String) async throws {
                #expect(await waitUntil { says(text, in: question) }, "\(text)")
                // AppKit may lay it out a turn later.
                try await Task.sleep(for: .milliseconds(100))
                question.layoutIfNeeded()
                #expect(try buttons(of: question) == first, "\(text)")
                #expect(question.frame == frame, "\(text)")
            }
            try await settles(on: "No items will be deleted right away.")
            try await pages.store.move([old[0]], toCollection: work.id)
            try await settles(on: "1 item in History will be deleted soon.")
            try await pages.store.move([old[1]], toCollection: work.id)
            try await settles(on: "2 items in History will be deleted soon.")
            try await pages.store.move(old, toCollection: home.id)
            try await settles(on: "No items will be deleted right away.")
            await answer(question, "Cancel", on: page)
        }
    }
}
