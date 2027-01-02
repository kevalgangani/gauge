import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Files on disks that are slow or say nothing. None of these files exists.
extension PasteQueueTests {
    /// 150 files at 20 ms each: 12 in each step.
    static let slowly = Array(repeating: 12, count: 12) + [6]

    /// Runs `body` with these disks for the queue.
    func withDisks(_ body: @MainActor (Harness, MadeUpDisks) async throws -> Void) async throws {
        try await Harness.run { harness async throws in
            let disks = MadeUpDisks()
            defer { disks.letGo() }
            harness.queue.files.find = disks.find
            harness.panel.model.files.find = disks.find
            try await body(harness, disks)
        }
    }

    @Test(arguments: [false, true]) func manyFilesOnASlowDiskArePasted(all: Bool) async throws {
        try await withDisks { harness, disks in
            let (queue, requests) = (harness.queue, harness.panel.requests)
            try await harness.add(MadeUpDisks.item(150))
            let id = try harness.entry(0).id
            harness.mac.answer(Self.slowly, on: disks) { step in
                // With the last of them it is over.
                guard step < Self.slowly.count else { return }
                #expect(requests.saysItLooks == (step > 2) && queue.searched == (step > 2 ? [id] : []))
            }
            await queue.press(all: all).value
            #expect(harness.mac.written.map(\.urls.count) == [150] && harness.presses == 1)
            #expect(queue.entries.isEmpty && queue.searched.isEmpty && !requests.saysItLooks)
            #expect(harness.notices.isEmpty && requests.searches == 1)
            // It looked for each once, and not on the main thread.
            #expect(disks.asked.count == 150 && !disks.wasOnMainThread)
        }
    }

    /// Each is for one item, until the user is told to wait. The files of the first aren't looked for anew.
    @Test func pressesCountUntilTheNotice() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(150), Clips.text("b"), Clips.text("c"))
            harness.mac.answer(Self.slowly, on: disks) { step in
                if [1, 5, 7].contains(step) { harness.queue.press() }
                if step == 9 { harness.queue.press(all: true) }
            }
            await harness.queue.pasteNext()
            #expect(harness.mac.written.map(\.urls.count) == [150, 0] && harness.written.last == "b")
            #expect(harness.texts == ["c"] && disks.searches == 1 && harness.notices.isEmpty)
            // Then they count again.
            await harness.queue.pasteNext()
            #expect(harness.written.last == "c" && harness.queue.entries.isEmpty)
        }
    }

    /// The keys are held again just as the files are found, and for longer than 10 s after the first press.
    @Test func keysHeldAtTheEndBeginNoOtherSearch() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(60))
            let mac = harness.mac
            mac.answer(Array(repeating: 1, count: 59), on: disks) { step in
                guard step == 59 else { return }
                mac.keysAreDown = true
                let began = mac.time
                mac.whileWaiting = { _ in if began.duration(to: mac.time) >= .seconds(2) { mac.keysAreDown = false } }
                await disks.answer(1)
            }
            await harness.queue.pasteNext()
            #expect(harness.mac.written.map(\.urls.count) == [60] && harness.presses == 1)
            #expect(disks.searches == 1)
        }
    }

    /// One paste reads its item once, and looks for its files once.
    @Test func filesAreLookedForOnceWhenNothingIsWaitedFor() async throws {
        try await withDisks { harness, disks in
            disks.letGo()
            try await harness.add(MadeUpDisks.item(3))
            await harness.queue.pasteNext()
            #expect(harness.mac.written.map(\.urls.count) == [3] && disks.searches == 1 && disks.asked.count == 3)
        }
    }

    /// It stops as one that never answered does, and goes on once the disk is back.
    @Test func aDiskThatStopsAnsweringKeepsItsItem() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(30), Clips.text("b"))
            harness.mac.answer([10, 10], on: disks)
            await harness.queue.pasteNext()
            #expect(harness.notices == [.diskIsSilent] && harness.queue.silent.count == 1)
            #expect(harness.mac.written.isEmpty && harness.queue.entries.count == 2)
            await disks.answer(1)
            harness.mac.answer([9], on: disks)
            await harness.queue.pasteNext()
            #expect(harness.mac.written.map(\.urls.count) == [30] && harness.texts == ["b"])
            #expect(harness.queue.silent.isEmpty && disks.searches == 1)
        }
    }

    enum End: CaseIterable {
        case cleared, removed, panelOpened, turnedOff
    }

    @Test(arguments: End.allCases) func theUserCanEndTheWait(by end: End) async throws {
        try await withDisks { harness, disks in
            let (queue, requests) = (harness.queue, harness.panel.requests)
            try await harness.add(MadeUpDisks.item(150), Clips.text("b"))
            var steps = 0
            harness.mac.answer(Self.slowly, on: disks) { step in
                steps = step
                guard step == 5 else { return }
                #expect(requests.saysItLooks)
                switch end {
                case .cleared: queue.clear()
                case .removed: queue.remove(queue.entries[0].id)
                case .panelOpened: await harness.panel.open()
                case .turnedOff: harness.tool.isEnabled = false
                }
            }
            await queue.pasteNext()
            #expect(steps <= 6 && !requests.saysItLooks && queue.searched.isEmpty)
            // With the tool turned off nothing is said, and another one is pasted in place of one that is removed.
            #expect(harness.notices == ([.cleared, .panelOpened].contains(end) ? [.notPasted] : []))
            // Then the next one is next.
            #expect(harness.written == (end == .removed ? ["b"] : []))
        }
    }

    /// Without the permission the user has to paste, and learns of both.
    @Test(arguments: [true, false]) func aCopyOfSomeOfThemSaysSo(isSilent: Bool) async throws {
        try await withDisks { harness, disks in
            harness.mac.hasAccessibility = false
            harness.mac.passesDiskTime = isSilent
            if !isSilent {
                disks.lose("\(MadeUpDisks.share)/a 1.txt")
                disks.letGo()
            }
            try await harness.add(MadeUpDisks.item(1), Clips.text("b"), Clips.text("c"))
            await harness.queue.pasteAll()
            #expect(harness.written == ["b\nc"] && harness.notices == [.copiedInPart])
            #expect(harness.queue.entries.count == 1)
        }
    }
}
