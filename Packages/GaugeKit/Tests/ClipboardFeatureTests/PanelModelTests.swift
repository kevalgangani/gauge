import Foundation
import GaugeTestSupport
import Observation
import Testing

@testable import ClipboardFeature

/// Pins what the panel lists and what is selected in it, also while things change.
@MainActor
@Suite struct PanelModelTests {
    typealias Harness = PanelHarness

    /// Whoever waits at it goes on once it is open.
    @MainActor private final class Gate {
        private(set) var waiting = 0
        private var isOpen = false

        func wait() async {
            waiting += 1
            while !isOpen { await Task.yield() }
        }

        func open() { isOpen = true }
    }

    /// Every list that was shown, until it was replaced.
    @MainActor private final class Shown {
        private(set) var lists: [[String]] = []

        init(_ model: PanelModel) { watch(model) }

        private func watch(_ model: PanelModel) {
            withObservationTracking {
                _ = model.clips
            } onChange: {
                // Called right before it changes.
                MainActor.assumeIsolated {
                    self.lists.append(model.clips.map(\.excerpt))
                    self.watch(model)
                }
            }
        }
    }

    // MARK: Opening

    @Test func itOpensOnTheNewestWithAnEmptySearch() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            let model = harness.model
            #expect(harness.texts == ["c", "b", "a"] && model.total == 3)
            #expect(harness.selected == ["c"])
            model.search = "a"
            model.filter = .pinned
            model.kind = .link
            model.dialog = .delete([1])
            model.didClose()
            await harness.open()
            #expect(model.search.isEmpty && model.filter == .all && model.kind == nil && model.dialog == nil)
            #expect(harness.texts == ["c", "b", "a"] && harness.selected == ["c"])
        }
    }

    @Test func itOpensAStoreThatNobodyOpened() async throws {
        try await Harness.run { harness async throws in
            try await harness.store.save("a")
            let store = ClipStore(directory: harness.store.directory)
            let model = PanelModel(
                store: store, recorder: harness.recorder, paster: harness.model.paster, settings: harness.settings,
                openURL: { _ in })
            await model.willOpen(from: nil)
            #expect(model.clips.map(\.excerpt) == ["a"])
            model.didClose()
        }
    }

    @Test func openingAndClosingQuicklyEndsAsItShould() async throws {
        try await Harness.run { harness async throws in
            try await harness.store.save("a")
            let busy = await harness.keepStoreBusy()
            let model = harness.model
            let first = Task { await harness.open() }
            await Task.yield()
            model.didClose()
            let second = Task { await harness.open() }
            await Task.yield()
            model.didClose()
            harness.store.letGo()
            try await busy.value
            await first.value
            await second.value
            #expect(model.clips.isEmpty)
            await harness.open()
            #expect(harness.texts == ["busy", "a"] && harness.selected == ["busy"])
        }
    }

    // MARK: Changes while it is open

    @Test func aNewCopyAppearsFirstAndKeepsTheSelection() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            #expect(harness.selected == ["b"])
            try await harness.store.save("c")
            #expect(await waitUntil { harness.texts == ["c", "b", "a"] })
            #expect(harness.selected == ["b"])
        }
    }

    @Test func aNewCopyPushesNothingOutOfAFullList() async throws {
        try await Harness.run { harness async throws in
            for number in 1...100 { try await harness.store.save("n\(number)") }
            await harness.open()
            try harness.select("n1")
            try await harness.store.save("new")
            #expect(await waitUntil { harness.texts.first == "new" })
            #expect(harness.texts.count == 101 && harness.selected == ["n1"])
        }
    }

    @Test func nothingIsReadWhileItIsClosed() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            harness.model.didClose()
            try await harness.store.save("b")
            try await Task.sleep(for: .milliseconds(30))
            #expect(harness.texts == ["a"])
        }
    }

    // MARK: Searching

    @Test func searchingSelectsTheFirstMatch() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "apple", "pear", "apple pie", "plum")
            try harness.select("pear")
            harness.model.search = "apple"
            #expect(await waitUntil { harness.texts == ["apple pie", "apple"] })
            #expect(harness.selected == ["apple pie"] && harness.model.total == 2)
            #expect(harness.mac.waits.contains(.milliseconds(80)))
            harness.model.search = ""
            harness.model.kind = .link
            #expect(await waitUntil { harness.texts.isEmpty })
            #expect(harness.model.selection.isEmpty)
        }
    }

    @Test func aSearchWaitsForTheLastKey() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "apple", "pear")
            let gate = Gate()
            harness.mac.whileWaiting = { _ in await gate.wait() }
            harness.model.search = "a"
            harness.model.search = "ap"
            harness.model.search = "apple"
            #expect(await waitUntil { gate.waiting == 3 })
            #expect(harness.texts == ["pear", "apple"])
            gate.open()
            #expect(await waitUntil { harness.texts == ["apple"] })
        }
    }

    @Test func aSlowSearchNeverReplacesANewerOne() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "apple", "pear")
            let shown = Shown(harness.model)
            let busy = await harness.keepStoreBusy()
            harness.model.search = "apple"
            // It waits for the store now, and the next one for the last key.
            try await Task.sleep(for: .milliseconds(30))
            let gate = Gate()
            harness.mac.whileWaiting = { _ in await gate.wait() }
            harness.model.search = "pear"
            harness.store.letGo()
            try await busy.value
            try await Task.sleep(for: .milliseconds(30))
            gate.open()
            #expect(await waitUntil { harness.texts == ["pear"] })
            #expect(!shown.lists.isEmpty && !shown.lists.contains(["apple"]))
            #expect(harness.selected == ["pear"])
        }
    }

    /// Return right after the last letter is meant for what was searched for.
    @Test func returnWaitsForTheSearch() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "apple", "pear")
            let gate = Gate()
            harness.mac.whileWaiting = { duration in if duration == .milliseconds(80) { await gate.wait() } }
            harness.model.search = "apple"
            await harness.model.perform(.paste)
            gate.open()
            #expect(harness.written == ["apple"])
        }
    }

    // MARK: More items

    @Test func moreAreLoadedAHundredAtATime() async throws {
        try await Harness.run { harness async throws in
            for number in 1...250 { try await harness.store.save("n\(number)") }
            await harness.open()
            let model = harness.model
            #expect(model.clips.count == 100 && model.total == 250)
            await model.loadMore()
            #expect(model.clips.count == 200)
            // Several cards ask at once.
            async let first: Void = model.loadMore()
            async let second: Void = model.loadMore()
            _ = await (first, second)
            #expect(harness.texts == (1...250).reversed().map { "n\($0)" })
            await model.loadMore()
            #expect(model.clips.count == 250)
        }
    }

    @Test func deletingAndCopyingWhileMoreLoadLeavesNoGaps() async throws {
        try await Harness.run { harness async throws in
            for number in 1...250 { try await harness.store.save("n\(number)") }
            await harness.open()
            let model = harness.model
            let busy = await harness.keepStoreBusy()
            async let more: Void = model.loadMore()
            async let deleting: Void = model.perform(.delete)
            await Task.yield()
            harness.store.letGo()
            try await busy.value
            _ = await (more, deleting)
            let expected = ["busy"] + (51...249).reversed().map { "n\($0)" }
            #expect(await waitUntil { Array(harness.texts.prefix(200)) == expected })
            #expect(Set(model.clips.map(\.id)).count == model.clips.count && model.total == 250)
        }
    }

    // MARK: Errors

    @Test func aListThatCannotBeReadSaysSo() async throws {
        try await Harness.run { harness async throws in
            let parent = harness.store.parent.appending(path: "file")
            try Data().write(to: parent)
            let store = ClipStore(directory: parent.appending(path: "Clipboard"))
            let model = PanelModel(
                store: store, recorder: harness.recorder, paster: harness.model.paster, settings: harness.settings,
                openURL: { _ in })
            await model.willOpen(from: nil)
            #expect(model.problem == .loading && model.clips.isEmpty)
            try FileManager.default.removeItem(at: parent)
            await model.load()
            #expect(model.problem == nil)
            model.didClose()
        }
    }
}
