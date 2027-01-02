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

    /// Nothing goes to another app, or over what was copied since the user was told to wait, and that is said.
    @Test(arguments: Move.allCases) func whoeverMovedOnGetsNothing(by move: Move) async throws {
        for all in [false, true] {
            try await withDisks { harness, disks in
                try await harness.add(MadeUpDisks.item(150), Clips.text("b"))
                var steps = 0
                harness.mac.answer(Self.slowly, on: disks) {
                    steps = $0
                    // The one in line was pressed before that too.
                    if steps == 1 { harness.queue.press() }
                    if steps == 5 { self.move(harness, by: move) }
                }
                await harness.queue.press(all: all).value
                #expect(steps <= 6 && harness.mac.written.isEmpty && harness.presses == 0)
                #expect(harness.queue.entries.count == 2 && harness.queue.searched.isEmpty)
                #expect(harness.notices == [.notPasted] && disks.searches == 1)
            }
        }
    }

    /// As long as nobody was told to wait, files are pasted as a text is: a copy stops nothing, and in another app
    /// they are on the clipboard, with a word about that.
    @Test(arguments: Move.allCases) func beforeTheNoticeFilesArePastedAsTexts(by move: Move) async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(20))
            // The user has moved on before any file is found.
            harness.mac.answer([], on: disks) { step in
                if step == 1 {
                    self.move(harness, by: move)
                    disks.letGo()
                }
                // No step is over before all is found. After a copy they are looked for once more.
                _ = await waitUntil { harness.queue.files.isIdle }
            }
            await harness.queue.pasteNext()
            #expect(harness.mac.written.map(\.urls.count) == [20] && harness.queue.entries.isEmpty)
            #expect(harness.presses == (move == .copy ? 1 : 0))
            #expect(harness.notices == (move == .copy ? [] : [.copied]))
        }
    }

    /// The clipboard is compared with what was there at the press, also when the press was in line until then.
    @Test(arguments: [false, true]) func aCopyBeforeTheNoticeIsKept(isInLine: Bool) async throws {
        for all in [false, true] {
            try await withDisks { harness, disks in
                if isInLine { try await harness.add(Clips.text("a")) }
                try await harness.add(MadeUpDisks.item(150))
                harness.mac.answer(Self.slowly, on: disks) { if $0 == 1 { harness.mac.copy("new") } }
                if isInLine { harness.queue.press() }
                await harness.queue.press(all: all).value
                #expect(harness.mac.written.count == (isInLine ? 1 : 0) && harness.presses == harness.mac.written.count)
                #expect(harness.queue.entries.count == 1 && harness.notices == [.notPasted])
            }
        }
    }

    /// The same while the keys of the shortcut are still held, and its files aren't looked for yet.
    @Test func aCopyWhileTheKeysAreHeldIsKept() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(150))
            let (mac, began) = (harness.mac, harness.mac.time)
            mac.keysAreDown = true
            mac.whileWaiting = { _ in
                guard began.duration(to: mac.time) >= .seconds(3) else { return }
                mac.copy("new")
                mac.keysAreDown = false
                mac.answer(Self.slowly, on: disks)
            }
            await harness.queue.pasteNext()
            #expect(mac.written.isEmpty && harness.queue.entries.count == 1 && harness.notices == [.notPasted])
        }
    }

    /// The files are looked for again after the text, and only then their disk is slow.
    @Test func aCopyAfterTheFirstOfSeveralIsKept() async throws {
        try await withDisks { harness, disks in
            try await harness.add(Clips.text("a"), MadeUpDisks.item(12))
            harness.mac.answer([12], on: disks) { step in
                if step == 5 { harness.mac.copy("new") }
                if step == 6 { disks.letGo() }
            }
            await harness.queue.pasteAll()
            #expect(harness.written == ["a"] && harness.presses == 1)
            #expect(harness.queue.entries.map(\.clip.kind) == [.files])
            #expect(harness.notices == [.restNotPasted])
        }
    }

    /// The same right after the first, when another app could be writing it anew.
    @Test func aCopyRightAfterTheFirstOfSeveralIsKept() async throws {
        try await withDisks { harness, disks in
            try await harness.add(Clips.text("a"), MadeUpDisks.item(150))
            harness.mac.answer(Self.slowly, on: disks)
            harness.mac.onPress = { harness.mac.copy("new") }
            await harness.queue.pasteAll()
            #expect(harness.written == ["a"] && harness.presses == 1 && harness.notices == [.restNotPasted])
            await harness.panel.recorder.flush()
            #expect(try await harness.store.list().contains("new"))
        }
    }

    /// The user copied something and took the rest out too, so there are no items that weren't pasted.
    @Test func nothingIsSaidOfARestThatIsntThere() async throws {
        try await withDisks { harness, disks in
            try await harness.add(Clips.text("a"), MadeUpDisks.item(12))
            harness.mac.answer([12], on: disks) { step in
                if step == 5 {
                    harness.mac.copy("new")
                    if let id = harness.queue.entries.last?.id { harness.queue.remove(id) }
                }
                if step == 6 { disks.letGo() }
            }
            await harness.queue.pasteAll()
            #expect(harness.written == ["a"] && harness.panel.requests.searches == 1)
            #expect(harness.notices == [])
        }
    }

    /// Something was pasted by then.
    @Test func emptyingItHalfwaySaysNothing() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(150), Clips.text("b"))
            harness.mac.answer(Self.slowly, on: disks)
            harness.mac.onPress = { harness.queue.clear() }
            await harness.queue.pasteAll()
            #expect(harness.presses == 1 && harness.notices.isEmpty && harness.panel.requests.searches == 1)
        }
    }

    // MARK: An app that writes what is copied anew

    /// Such an app does so at each copy and paste, a moment after it.
    private func addRewriter(to mac: MadeUpMac) { mac.onPress = { mac.rewrite() } }

    @Test(arguments: [false, true]) func twoQuickPressesPasteBoth(isSlow: Bool) async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(3, on: MadeUpDisks.other), MadeUpDisks.item(150))
            addRewriter(to: harness.mac)
            if isSlow { harness.mac.answer(Self.slowly, on: disks) } else { disks.letGo() }
            disks.allow(3, on: MadeUpDisks.other)
            harness.queue.press()
            await harness.queue.pasteNext()
            #expect(harness.mac.written.map(\.urls.count) == [3, 150] && harness.presses == 2)
            #expect(harness.queue.entries.isEmpty && harness.notices.isEmpty)
        }
    }

    @Test(arguments: [false, true]) func pasteAllComesToItsEnd(isSlow: Bool) async throws {
        try await withDisks { harness, disks in
            let (few, many) = (MadeUpDisks.item(3, on: MadeUpDisks.other), MadeUpDisks.item(150))
            try await harness.add(few, Clips.text("b"), many, Clips.text("d"))
            addRewriter(to: harness.mac)
            if isSlow { harness.mac.answer(Self.slowly, on: disks) } else { disks.letGo() }
            disks.allow(3, on: MadeUpDisks.other)
            await harness.queue.pasteAll()
            #expect(harness.mac.written.map(\.urls.count) == [3, 0, 150, 0] && harness.presses == 4)
            #expect(harness.queue.entries.isEmpty && harness.notices.isEmpty)
        }
    }

    /// Only once for each write of Gauge: what comes after that is a copy of the user.
    @Test func aCopyAfterTheRewriteEndsTheWait() async throws {
        try await withDisks { harness, disks in
            try await harness.add(Clips.text("a"), MadeUpDisks.item(150))
            addRewriter(to: harness.mac)
            harness.mac.answer(Self.slowly, on: disks) { if $0 == 5 { harness.mac.copy("new") } }
            harness.queue.press()
            await harness.queue.pasteNext()
            #expect(harness.mac.written.count == 1 && harness.notices == [.notPasted])
        }
    }

    /// The user was told to wait, so the end isn't silent either when the keys are held for too long.
    @Test func keysThatAreHeldForTooLongAfterTheNoticeSaySo() async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(30), Clips.text("b"))
            harness.mac.answer([10, 10, 9], on: disks) { step in
                guard step == 3 else { return }
                harness.mac.keysAreDown = true
                await disks.answer(1)
            }
            await harness.queue.pasteNext()
            #expect(harness.mac.written.isEmpty && harness.queue.entries.count == 2)
            #expect(harness.notices == [.notPasted])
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
            // The made-up time would pass on a busy Mac until they are handed over.
            _ = await waitUntil { harness.queue.files.isIdle }
            mac.whileWaiting = { _ in
                guard mac.keysAreDown else { return }
                await act()
                mac.keysAreDown = false
            }
        }
    }

    /// Without the permission it is only copied. A copy in the moment of the writing is replaced, once, unless the user
    /// was told to wait.
    @Test(arguments: [true, false]) func aCopyInTheMomentOfTheWritingStaysAfterTheNotice(isTold: Bool) async throws {
        try await withDisks { harness, disks in
            try await harness.add(MadeUpDisks.item(isTold ? 30 : 3), Clips.text("b"))
            let mac = harness.mac
            if isTold { mac.answer([10, 10, 9, 1], on: disks) } else { disks.letGo() }
            mac.hasAccessibility = false
            var copies = 0
            mac.afterWrite = {
                copies += 1
                if copies == 1 { mac.copy("new") }
            }
            await harness.queue.pasteNext()
            #expect(mac.written.count == (isTold ? 1 : 2) && harness.queue.entries.count == (isTold ? 2 : 1))
            #expect(harness.notices == [isTold ? .notPasted : .copied])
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
