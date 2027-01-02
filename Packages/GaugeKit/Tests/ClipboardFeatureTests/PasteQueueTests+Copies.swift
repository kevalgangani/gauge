import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that no copy is lost because Gauge replaces it before the recorder has looked, and that all rules count for it.
extension PasteQueueTests {
    /// How far the recorder is with a copy when Gauge wants to replace it.
    enum Phase: CaseIterable {
        case unnoticed, noticed, saved
    }

    enum Content: CaseIterable {
        case text, picture

        var copied: Copied {
            switch self {
            case .text: StoreHarness.copied("late")
            case .picture: StoreHarness.picture(3, count: 5_000_000)
            }
        }
    }

    /// Waits until the history has `count` items, and gives them, the newest first.
    private func history(_ harness: Harness, _ count: Int) async throws -> [Clip] {
        let store = harness.store.store
        var clips: [Clip] = []
        for _ in 0..<1_000 {
            clips = try await store.clips(.all, kind: nil, matching: "", offset: 0, limit: 100)
            if clips.count >= count { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        // One too many would come late.
        try await Task.sleep(for: .milliseconds(20))
        #expect(try await store.count(.all, kind: nil, matching: "") == count)
        return clips
    }

    /// Waits while the store or the recorder may still do something.
    private func texts(_ harness: Harness, _ count: Int) async throws -> Set<String> {
        Set(try await history(harness, count).map(\.excerpt))
    }

    /// Holds the keys until `act` was done, which is once.
    private func whileKeysAreHeld(_ harness: Harness, _ act: @escaping @MainActor () async -> Void) {
        let mac = harness.mac
        mac.keysAreDown = true
        mac.whileWaiting = { duration in
            guard duration == .milliseconds(50), mac.keysAreDown else { return }
            mac.keysAreDown = false
            await act()
        }
    }

    // MARK: The recorder's timer

    /// ⌃⌥⌘V, and ⌘C with ⌘ still held.
    @Test(arguments: Phase.allCases, Content.allCases)
    func aCopyWhileThePressWaitsIsKept(phase: Phase, content: Content) async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            let (mac, gate) = (harness.mac, Gate())
            whileKeysAreHeld(harness) {
                let goOn = mac.whileWaiting
                if phase == .noticed {
                    mac.whileWaiting = { if $0 == .milliseconds(100) { await gate.wait() } else { await goOn($0) } }
                }
                mac.copy(.copied(content.copied))
                switch phase {
                case .unnoticed: break
                case .saved: await harness.panel.recorder.check()
                case .noticed:
                    mac.fire(0.5)
                    _ = await waitUntil { gate.waiting == 1 }
                }
            }
            await harness.queue.pasteNext()
            // It is read once, whoever is first.
            #expect(mac.reads.count == 3)
            gate.open()
            mac.fire(0.5)
            #expect(harness.written == ["a"] && harness.presses == 1 && harness.notices.isEmpty)
            let clips = try await history(harness, 3)
            let late = clips.filter { !["a", "b"].contains($0.excerpt) }
            #expect(late.map(\.kind) == [content == .text ? .text : .image])
            #expect(await waitUntil { harness.queue.entries.count == 2 })
            #expect(harness.texts == ["b", content == .text ? "late" : ""])
        }
    }

    @Test func aCopyShortlyBeforeThePressIsKept() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.mac.copy("late")
            await harness.queue.pasteNext()
            #expect(harness.written == ["a"] && harness.presses == 1)
            #expect(try await texts(harness, 2) == ["a", "late"])
            #expect(await waitUntil { harness.texts == ["late"] })
        }
    }

    /// Not even when nothing else is left to paste.
    @Test func aPressPastesNothingThatWasCopiedLater() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            whileKeysAreHeld(harness) {
                harness.mac.copy("late")
                harness.queue.remove(harness.queue.entries[0].id)
                await harness.panel.recorder.check()
            }
            harness.queue.press()
            await harness.queue.press().value
            #expect(harness.written.isEmpty && harness.texts == ["late"])
        }
    }

    // MARK: Each write

    @Test func copiesBetweenThePartsOfAMixAreKept() async throws {
        try await Harness.run { harness async throws in
            try await harness.add(Clips.text("a"), StoreHarness.picture(), Clips.text("b"))
            harness.queue.isOpen = true
            var copies = ["first", "second"]
            harness.mac.whileWaiting = { duration in
                if duration == .milliseconds(300), !copies.isEmpty { harness.mac.copy(copies.removeFirst()) }
            }
            await harness.queue.pasteAll()
            #expect(harness.written == ["a", "", "b"] && harness.presses == 3)
            #expect(await waitUntil { harness.texts == ["first", "second"] })
            let order = try await history(harness, 5).map(\.excerpt).filter { ["first", "second"].contains($0) }
            #expect(order == ["second", "first"])
        }
    }

    /// Between the writing and ⌘V, and in the middle of the writing.
    @Test(arguments: [true, false]) func aCopyThatMakesItWriteAgainIsKept(isInTheMiddle: Bool) async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            let mac = harness.mac
            let copy = {
                (mac.afterWrite, mac.whileEmpty) = ({}, nil)
                mac.copy("late")
            }
            if isInTheMiddle { mac.whileEmpty = copy } else { mac.afterWrite = copy }
            await harness.queue.pasteNext()
            #expect(harness.written.last == "a" && harness.presses == 1 && harness.notices.isEmpty)
            #expect(harness.log == ["write", "write", "press"])
            #expect(try await texts(harness, 2) == ["a", "late"])
            #expect(await waitUntil { harness.texts == ["late"] })
        }
    }

    @Test(arguments: [PanelAction.paste, .copy]) func thePanelLosesNoCopyEither(action: PanelAction) async throws {
        try await Harness.run { harness async throws in
            try await harness.panel.open(with: "a")
            harness.mac.copy("late")
            await harness.panel.model.perform(action)
            #expect(harness.written == ["a"])
            #expect(try await texts(harness, 2) == ["a", "late"])
        }
    }

    @Test func withoutAccessibilityNoCopyIsLostEither() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.mac.hasAccessibility = false
            harness.mac.copy("late")
            await harness.queue.pasteNext()
            #expect(harness.written == ["a"] && harness.notices == [.copied])
            #expect(try await texts(harness, 2) == ["a", "late"])
        }
    }

    // MARK: The rules

    enum Reason: CaseIterable {
        case marked, listedApp, paused, noAccess
    }

    @Test(arguments: Reason.allCases) func whatMustNotBeSavedIsNot(reason: Reason) async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            let reads = harness.mac.reads.count
            harness.mac.copy("private")
            switch reason {
            case .marked: harness.mac.isMarked = true
            case .listedApp: harness.panel.settings.skippedApps = ["com.example.front"]
            case .paused: harness.panel.recorder.isPaused = true
            case .noAccess: harness.mac.access = .denied
            }
            await harness.queue.pasteNext()
            #expect(harness.presses == 1 && harness.queue.entries.isEmpty)
            #expect(try await texts(harness, 1) == ["a"])
            if [.paused, .noAccess].contains(reason) { #expect(harness.mac.reads.count == reads) }
        }
    }

    /// The app adds it after the text, while Gauge reads.
    @Test func aMarkThatComesWhileItIsReadCounts() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.mac.copy("private")
            harness.mac.afterReading = { harness.mac.isMarked = true }
            await harness.queue.pasteNext()
            #expect(harness.presses == 1)
            #expect(try await texts(harness, 1) == ["a"])
        }
    }

    /// Some apps mark it just after putting it there. It is as old as for the timer before it is read.
    @Test(arguments: [true, false]) func aMarkThatComesLateCounts(isPanel: Bool) async throws {
        try await Harness.run { harness async throws in
            try await harness.panel.open(with: "a")
            let mac = harness.mac
            harness.queue.add(harness.panel.model.clips)
            mac.copy("private")
            mac.whileWaiting = { _ in mac.isMarked = true }
            if isPanel { await harness.panel.model.perform(.copy) } else { await harness.queue.pasteNext() }
            #expect(harness.written == ["a"])
            #expect(mac.waits.reduce(.zero, +) == .milliseconds(100))
            #expect(try await texts(harness, 1) == ["a"])
        }
    }

    /// Nothing more is waited for, and it is from the app that was in front then.
    @Test func aCopyIsNoticedWhileTheKeysAreHeld() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            let (mac, began) = (harness.mac, harness.mac.time)
            mac.keysAreDown = true
            mac.whileWaiting = { _ in
                switch began.duration(to: mac.time) {
                case .milliseconds(50): mac.copy("late")
                case .milliseconds(150): mac.app = ClipSource(bundleID: "com.example.other")
                case .milliseconds(250): mac.keysAreDown = false
                default: break
                }
            }
            await harness.queue.pasteNext()
            #expect(harness.presses == 1 && began.duration(to: mac.time) == .milliseconds(250))
            let late = try await history(harness, 2).first { $0.excerpt == "late" }
            #expect(late?.source.bundleID == "com.example.front")
        }
    }

    /// The timer leaves alone what Gauge wrote.
    @Test func whatGaugeWroteIsNotReadAgain() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            await harness.queue.pasteNext()
            let (reads, waits) = (harness.mac.reads.count, harness.mac.waits.count)
            for _ in 0..<2 { await harness.panel.recorder.check() }
            #expect(harness.mac.reads.count == reads && harness.mac.waits.count == waits)
        }
    }

    // MARK: A copy that comes in parts

    /// Some apps empty the clipboard first and write to it later, which is one change.
    @Test(arguments: [2, 99]) func anEmptyCopyIsLookedAtForAWhile(looks: Int) async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.mac.copy(.nothing)
            var left = looks
            harness.mac.whileReading = { left -= 1 }
            harness.mac.whileWaiting = { _ in if left == 0 { harness.mac.fill("late") } }
            let began = harness.mac.time
            await harness.queue.pasteNext()
            harness.mac.whileReading = {}
            #expect(harness.written == ["a"] && harness.presses == 1)
            #expect(began.duration(to: harness.mac.time) <= .milliseconds(500))
            #expect(try await texts(harness, looks == 2 ? 2 : 1) == (looks == 2 ? ["a", "late"] : ["a"]))
        }
    }

    // MARK: Looking again

    enum Change: CaseIterable {
        case removed, deleted, edited
    }

    /// It is the history and the queue of that moment that count.
    @Test(arguments: Change.allCases) func aMixIsLookedAtAgainBeforeEachPart(change: Change) async throws {
        try await Harness.run { harness async throws in
            try await harness.add(Clips.text("a"), StoreHarness.picture(), Clips.text("b"), Clips.text("c"))
            let entry = try harness.entry(2)
            let store = harness.store.store
            harness.mac.whileWaiting = { _ in
                guard harness.presses == 1 else { return }
                switch change {
                case .removed: harness.queue.remove(entry.id)
                case .deleted: try? await store.delete([entry.clip.id])
                case .edited: _ = try? await store.replaceText(entry.clip.id, with: "new")
                }
            }
            let before = try await store.clips([entry.clip.id]).first?.date
            harness.store.wait(5)
            await harness.queue.pasteAll()
            #expect(harness.written == ["a", "", change == .edited ? "new\nc" : "c"] && harness.presses == 3)
            #expect(harness.queue.entries.isEmpty)
            // It wasn't used.
            if change == .removed { #expect(try await store.clips([entry.clip.id]).first?.date == before) }
        }
    }

    /// Unlike one that was taken out, it wasn't meant to go.
    @Test(arguments: [true, false]) func filesThatAreGoneBeforeTheirPartStay(isSilent: Bool) async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                try await harness.add(Clips.text("a"), try Clips.files(files), Clips.text("b"))
                let hang = Hang()
                harness.mac.onPress = {
                    if isSilent {
                        harness.mac.passesDiskTime = true
                        harness.queue.files.find = { content, _ in await hang.wait(for: content) }
                    } else {
                        harness.queue.files.find = { _, _ in [] }
                    }
                }
                await harness.queue.pasteAll()
                #expect(harness.written == ["a", "b"] && harness.presses == 2)
                #expect(harness.texts == ["a.txt"])
                #expect(harness.queue.missing.count == (isSilent ? 0 : 1))
                #expect(harness.notices == [isSilent ? .filesLeftOut : .filesGone])
                hang.letGo()
            }
        }
    }

    /// Nothing is left of that part, and the next one is pasted.
    @Test func aPartThatIsGoneIsPassedOver() async throws {
        try await Harness.run { harness async throws in
            try await harness.add(Clips.text("a"), StoreHarness.picture(), Clips.text("b"))
            let id = try harness.entry(1).id
            harness.mac.onPress = { harness.queue.remove(id) }
            await harness.queue.pasteAll()
            #expect(harness.written == ["a", "b"] && harness.presses == 2 && harness.queue.entries.isEmpty)
        }
    }

    // MARK: The panel

    /// The user looks at it now, and pressed before.
    @Test func aPanelThatIsOpenedMeanwhileStaysOpen() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            whileKeysAreHeld(harness) { await harness.panel.open() }
            await harness.queue.pasteNext()
            #expect(harness.panel.model.isOpen && harness.log.isEmpty && harness.notices.isEmpty)
            #expect(harness.texts == ["a", "b"])
            // This one was pressed with the panel open.
            await harness.queue.pasteNext()
            #expect(!harness.panel.model.isOpen && harness.written == ["a"])
        }
    }

    @Test func aPanelThatIsClosedAgainStopsNothing() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            whileKeysAreHeld(harness) {
                await harness.panel.open()
                harness.panel.model.closePanel()
                harness.panel.model.didClose()
            }
            await harness.queue.pasteNext()
            #expect(harness.written == ["a"] && harness.presses == 1)
        }
    }
}
