import Foundation
import GaugeTestSupport
import GaugeUI
import Testing

@testable import ClipboardFeature

/// Pins what joins the queue and what leaves it.
@MainActor
@Suite struct PasteQueueTests {
    typealias Harness = QueueHarness

    // MARK: What joins

    @Test func copiesJoinWhileItIsOpen() async throws {
        try await Harness.run { harness async throws in
            await harness.copy("before")
            harness.tool.isQueueOpen.toggle()
            await harness.copy("a")
            await harness.copy("b")
            harness.tool.isQueueOpen.toggle()
            await harness.copy("after")
            #expect(harness.texts == ["a", "b"])
        }
    }

    /// What was lined up is there when the box is opened again.
    @Test func closingItKeepsWhatIsInIt() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.queue.isOpen = false
            harness.queue.isOpen = true
            await harness.copy("b")
            #expect(harness.texts == ["a", "b"])
        }
    }

    @Test func whatIsNotSavedIsNotQueued() async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            harness.mac.copy("private")
            harness.mac.isMarked = true
            await harness.panel.recorder.check()
            harness.panel.recorder.isPaused = true
            await harness.copy("paused")
            harness.panel.recorder.isPaused = false
            await harness.copy("a")
            #expect(harness.texts == ["a"])
        }
    }

    @Test func hiddenItemsHaveNoText() async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            harness.mac.copy(.copied(Clips.secret("hunter2")))
            await harness.panel.recorder.check()
            let clip = try harness.entry(0).clip
            #expect(clip.isSecret && clip == clip.withoutContent)
            await harness.queue.pasteNext()
            #expect(harness.written == ["hunter2"])
        }
    }

    /// Shown in the panel, it is still hidden here.
    @Test func whatWasShownInThePanelStaysHidden() async throws {
        try await Harness.run { harness async throws in
            let clip = try await harness.store.save("hunter2", isSecret: true)
            await harness.panel.open()
            await harness.panel.model.perform(.showHidden, on: [clip.id])
            harness.queue.isOpen = true
            await harness.panel.model.perform(.copy, on: [clip.id])
            await harness.panel.model.perform(.addToQueue, on: [clip.id])
            #expect(harness.texts == ["", ""])
        }
    }

    @Test func copyingFromThePanelAddsPastingDoesNot() async throws {
        try await Harness.run { harness async throws in
            let model = harness.panel.model
            try await harness.panel.open(with: "a", "b", "c")
            await model.perform(.copy, on: [try harness.panel.id("c")])
            harness.queue.isOpen = true
            await model.perform(.copy, on: [try harness.panel.id("a")])
            await model.perform(.paste, on: [try harness.panel.id("b")])
            // It has Gauge's mark, which the reader passes over.
            #expect(harness.texts == ["a"])
        }
    }

    /// Nothing is on the clipboard then.
    @Test func aCopyThatFailsAddsNothing() async throws {
        try await Harness.run { harness async throws in
            try await harness.panel.open(with: "a")
            harness.queue.isOpen = true
            harness.mac.takesItems = false
            await harness.panel.model.perform(.copy)
            #expect(harness.queue.entries.isEmpty)
        }
    }

    @Test func addToQueueOpensTheBox() async throws {
        try await Harness.run { harness async throws in
            try await harness.panel.open(with: "a", "b")
            harness.panel.model.selectAll()
            await harness.panel.model.perform(.addToQueue)
            #expect(harness.queue.isOpen && harness.texts == ["b", "a"])
        }
    }

    @Test func theSameTwiceIsThereTwice() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "a")
            #expect(harness.texts == ["a", "a"])
            #expect(Set(harness.queue.entries.map(\.id)).count == 2)
            await harness.queue.pasteNext()
            #expect(harness.texts == ["a"])
        }
    }

    // MARK: Changing it

    @Test func itemsAreMovedAndRemoved() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b", "c")
            harness.queue.move(from: [2], to: 0)
            #expect(harness.texts == ["c", "a", "b"])
            harness.queue.move(from: [0], to: 2)
            #expect(harness.texts == ["a", "c", "b"])
            harness.queue.remove(try harness.entry(2).id)
            #expect(harness.texts == ["a", "c"])
            harness.queue.clear()
            #expect(harness.queue.entries.isEmpty && harness.queue.isOpen)
        }
    }

    @Test func deletedItemsLeaveTheQueue() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b", "a", "c")
            let clip = try harness.entry(0).clip
            try await harness.store.store.delete([clip.id])
            #expect(await waitUntil { harness.texts == ["b", "c"] })
            try await harness.store.store.clear()
            #expect(await waitUntil { harness.queue.entries.isEmpty })
        }
    }

    /// An item is hidden from its first secret copy on, and its row with it.
    @Test func itsRowsFollowTheHistory() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            let (first, second) = (try harness.entry(0).clip.id, try harness.entry(1).clip.id)
            _ = try await harness.store.store.replaceText(first, with: "edited")
            try await harness.store.save("b", isSecret: true)
            #expect(await waitUntil { harness.texts == ["edited", ""] })
            try await harness.store.store.stopHiding(second)
            #expect(await waitUntil { harness.texts == ["edited", "b"] })
        }
    }

    @Test func turnedOffItIsEmptyAndClosed() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.tool.isEnabled = false
            #expect(harness.queue.entries.isEmpty && !harness.queue.isOpen)
            harness.tool.isQueueOpen.toggle()
            #expect(!harness.tool.isQueueOpen)
            harness.tool.isEnabled = true
            harness.tool.isQueueOpen.toggle()
            #expect(harness.tool.isQueueOpen && harness.queue.entries.isEmpty)
        }
    }

    @Test func quittingEmptiesIt() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            await harness.tool.flush()
            #expect(harness.queue.entries.isEmpty)
        }
    }

    // MARK: Its shortcut and menu

    private func shortcut(_ harness: Harness) throws -> FeatureShortcut {
        try #require(harness.tool.shortcuts.first { $0.id == "clipboard.pasteNext" })
    }

    @Test func itsShortcutIsActiveOnlyWithEntries() async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            #expect(try !shortcut(harness).isActive())
            await harness.copy("a")
            harness.queue.isOpen = false
            #expect(try shortcut(harness).isActive())
            try shortcut(harness).action()
            #expect(await waitUntil { harness.queue.entries.isEmpty })
            #expect(harness.written == ["a"])
            #expect(try !shortcut(harness).isActive())
        }
    }

    /// The app registers the keys again only when it hears of a change.
    @Test func itTellsWhenItsShortcutBecomesActive() async throws {
        try await Harness.run { harness async throws in
            let isActive = try shortcut(harness).isActive
            await confirmation { confirm in
                withObservationTracking {
                    _ = isActive()
                } onChange: {
                    confirm()
                }
                await harness.line(up: "a")
            }
        }
    }

    @Test func theMenuOffersItOnlyWithEntries() async throws {
        try await Harness.run { harness async throws in
            @MainActor func titles() -> [String] {
                harness.tool.menu.map { if case .action(let title, _, _) = $0 { title } else { "" } }
            }
            #expect(titles() == ["Show History", "Pause Saving"])
            await harness.line(up: "a")
            #expect(titles() == ["Show History", "Paste Next", "Pause Saving"])
            guard case .action(_, let id, let run) = harness.tool.menu.dropFirst().first else { return }
            #expect(id == "clipboard.pasteNext")
            run()
            #expect(await waitUntil { harness.written == ["a"] })
        }
    }
}
