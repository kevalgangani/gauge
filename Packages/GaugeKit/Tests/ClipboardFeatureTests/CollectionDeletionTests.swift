import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what the question before a collection is deleted says about the items that go soon after.
@MainActor
@Suite(.survivesRunLoopStops, .serialized, .timeLimit(.minutes(2))) struct CollectionDeletionTests {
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
                #expect(!says("deleted soon", in: question) && !says("older than", in: question))
                #expect(says("The oldest ones are deleted when the history takes more than 500 MB.", in: question))
            } else {
                #expect(says("Items older than \(length[index]) are deleted", in: question))
                #expect(says("2 items in History will be deleted soon. You can't undo this.", in: question))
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
            #expect(says("2 items in History will be deleted soon. You can't undo this.", in: question))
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

    /// An old item comes into the collection from another one, and leaves it again.
    @Test func theNumberFollowsWhatHappensMeanwhile() async throws {
        try await SettingsPages.run { pages in
            let old = try await pages.harness.store.save("old").id
            let work = try await pages.store.addCollection("Work", .blue)
            let home = try await pages.store.addCollection("Home", .red, with: [old])
            pages.harness.store.wait(100 * 86_400)
            let page = try pages.open("collections")
            let delete = try await page.control(.button, "Delete Work")
            let question = try await page.window.laterSheet(openedBy: delete)
            #expect(!says("deleted soon", in: question))
            try await pages.store.move([old], toCollection: work.id)
            #expect(await waitUntil { says("1 item in History will be deleted soon.", in: question) })
            try await pages.store.move([old], toCollection: home.id)
            #expect(await waitUntil { !says("deleted soon", in: question) })
            await answer(question, "Cancel", on: page)
        }
    }
}
