import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What a press does when the user goes on to something else while its files are looked for.
extension PasteQueueTests {
    enum Move: CaseIterable {
        case otherApp, copy
    }

    private static let otherApp: pid_t = 777

    private func move(_ harness: Harness, by move: Move) {
        switch move {
        case .otherApp: harness.mac.front = Self.otherApp
        case .copy: harness.mac.copy("new")
        }
    }

    /// Nothing goes to another app, or over what was copied since. Only who was told to wait is told of that.
    @Test(arguments: Move.allCases, [1, 5]) func whoeverMovedOnGetsNothing(by move: Move, at step: Int) async throws {
        for all in [false, true] {
            try await withDisks { harness, disks in
                try await harness.add(MadeUpDisks.item(150), Clips.text("b"))
                var steps = 0
                harness.mac.answer(Self.slowly, on: disks) {
                    steps = $0
                    // The one in line was pressed before that too.
                    if steps == 1 { harness.queue.press() }
                    if steps == step { self.move(harness, by: move) }
                }
                await harness.queue.press(all: all).value
                #expect(steps <= step + 1 && harness.mac.written.isEmpty && harness.presses == 0)
                #expect(harness.queue.entries.count == 2 && harness.queue.searched.isEmpty)
                #expect(harness.notices == (step > 2 ? [.notPasted] : []) && disks.searches == 1)
            }
        }
    }

    /// The files were found, but the keys are still held.
    @Test(arguments: Move.allCases) func itIsLookedAtRightBeforeTheWriting(move: Move) async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(30), Clips.text("b"))
            whenFound(harness, disks) { self.move(harness, by: move) }
            await harness.queue.pasteNext()
            #expect(harness.mac.written.isEmpty && harness.queue.entries.count == 2)
            #expect(harness.notices == [.notPasted])
        }
    }

    /// Runs `act` after the files of a slow disk were found, and has the keys held until then.
    private func whenFound(_ harness: Harness, _ disks: MadeUpDisks, _ act: @escaping @MainActor () async -> Void) {
        let mac = harness.mac
        mac.answer([10, 10, 9], on: disks) { step in
            guard step == 3 else { return }
            mac.keysAreDown = true
            await disks.answer(1)
            mac.whileWaiting = { _ in
                guard mac.keysAreDown else { return }
                await act()
                mac.keysAreDown = false
            }
        }
    }

    /// Without the permission it is only copied. A copy in the moment of the writing is replaced otherwise, once.
    @Test func aCopyInTheMomentOfTheWritingStays() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(3), Clips.text("b"))
            disks.letGo()
            let mac = harness.mac
            mac.hasAccessibility = false
            mac.afterWrite = { mac.copy("new") }
            await harness.queue.pasteNext()
            #expect(mac.written.count == 1 && harness.notices.isEmpty && harness.queue.entries.count == 2)
        }
    }

    /// That one is taken first, as always.
    @Test func aCopyFromBeforeThePressEndsNothing() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(150))
            harness.mac.copy("before")
            harness.mac.answer(Self.slowly, on: disks)
            await harness.queue.pasteNext()
            #expect(harness.mac.written.map(\.urls.count) == [150] && harness.notices.isEmpty)
            await harness.panel.recorder.taking.saving?.value
            await harness.panel.recorder.waiting.finish()
            #expect(try await harness.store.store.count(.all, kind: nil, matching: "") == 2)
        }
    }

    /// It is for where the user is now.
    @Test func aPressAfterThatBeginsAnew() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(150), Clips.text("b"))
            harness.mac.answer(Self.slowly, on: disks) { step in
                guard step == 5 else { return }
                self.move(harness, by: .otherApp)
                harness.queue.press()
                disks.letGo()
            }
            await harness.queue.pasteNext()
            #expect(harness.mac.written.map(\.urls.count) == [150] && harness.presses == 1)
            #expect(harness.texts == ["b"])
        }
    }

    enum NextChange: CaseIterable {
        case moved, removed, deleted, cleared
    }

    /// The press is for the one that is next, and doesn't wait for the other any more.
    @Test(arguments: NextChange.allCases, [true, false])
    func anotherOneCanBecomeTheNext(by change: NextChange, isFound: Bool) async throws {
        try await withDisks { harness, disks in
            let (queue, store) = (harness.queue, harness.store.store)
            try await harness.add(MadeUpDisks.item(isFound ? 30 : 150), Clips.text("b"))
            let id = try harness.entry(0).clip.id
            @MainActor func act() async {
                switch change {
                case .moved: queue.move(from: [0], to: 2)
                case .removed: queue.remove(queue.entries[0].id)
                case .deleted: try? await store.delete([id])
                case .cleared:
                    for entry in queue.entries.dropFirst() { queue.remove(entry.id) }
                    try? await store.delete([id])
                }
            }
            var steps = 0
            if isFound {
                whenFound(harness, disks, act)
            } else {
                harness.mac.answer(Self.slowly, on: disks) {
                    steps = $0
                    if steps == 5 { await act() }
                }
            }
            await queue.pasteNext()
            #expect(steps <= 7)
            #expect(harness.written == (change == .cleared ? [] : ["b"]))
            #expect(queue.entries.map(\.clip.kind) == (change == .moved ? [.files] : []))
            #expect(harness.notices == (change == .cleared ? [.notPasted] : []))
        }
    }
}
