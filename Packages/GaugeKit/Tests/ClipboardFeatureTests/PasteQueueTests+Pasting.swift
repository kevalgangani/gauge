import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what Paste Next and Paste All do, and what stays in the queue.
extension PasteQueueTests {
    // MARK: One after another

    @Test func nextPastesTheFirstAndRemovesIt() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            await harness.queue.pasteNext()
            #expect(harness.written == ["a"] && harness.presses == 1)
            #expect(harness.texts == ["b"] && harness.notices.isEmpty)
            // It was used last.
            #expect(try await harness.store.list() == ["a", "b"])
        }
    }

    @Test func fastPressesPasteEachOnce() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b", "c")
            var times: [ContinuousClock.Instant] = []
            harness.mac.onPress = { times.append(harness.mac.time) }
            harness.mac.onWrite = {
                if let last = times.last { #expect(last.duration(to: harness.mac.time) >= .milliseconds(300)) }
            }
            async let first: Void = harness.queue.pasteNext()
            async let second: Void = harness.queue.pasteNext()
            _ = await (first, second)
            #expect(harness.written == ["a", "b"] && harness.presses == 2)
            #expect(harness.texts == ["c"])
            // Long after the two were done, and still too soon for the app.
            await harness.queue.pasteNext()
            #expect(harness.written == ["a", "b", "c"] && harness.queue.entries.isEmpty)
        }
    }

    @Test func morePressesThanItemsDoNothing() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.queue.press()
            await harness.queue.press().value
            #expect(harness.written == ["a"] && harness.notices.isEmpty)
        }
    }

    /// The user has gone elsewhere, so nothing is typed there.
    @Test func itPastesIntoTheAppInFrontAtThePress() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            let pasting = harness.queue.press()
            harness.mac.front = 777
            await pasting.value
            #expect(harness.presses == 0 && harness.notices == [.copied])
        }
    }

    @Test func thePanelClosesFirst() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            await harness.panel.open()
            await harness.queue.pasteNext()
            #expect(!harness.panel.model.isOpen)
            #expect(harness.mac.log.first == "close" && harness.presses == 1)
        }
    }

    @Test func whatIsGoneByThenIsLeftOut() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b", "c", "d")
            let ids = [try harness.entry(0).clip.id, try harness.entry(2).clip.id]
            let busy = await harness.panel.keepStoreBusy()
            let pressing = harness.queue.press()
            async let deleting: Void = harness.store.store.delete(ids)
            harness.store.letGo()
            try await busy.value
            try await deleting
            await pressing.value
            await harness.queue.pasteAll()
            #expect(harness.queue.entries.isEmpty)
            #expect(harness.written.last == "d" || harness.written.last == "b\nd")
            #expect(!harness.written.joined().contains("c"))
        }
    }

    @Test func whatIsTakenOutMeanwhileIsNotPasted() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                try await harness.add(try Clips.files(files), Clips.text("b"))
                let gate = Gate()
                harness.queue.findFiles = { content in
                    await gate.wait()
                    return ClipJoiner.urls(of: content)
                }
                let pasting = harness.queue.press()
                #expect(await waitUntil { gate.waiting == 1 })
                harness.queue.remove(try harness.entry(0).id)
                gate.open()
                await pasting.value
                #expect(harness.written == ["b"] && harness.queue.entries.isEmpty)
            }
        }
    }

    // MARK: Without Accessibility

    @Test func withoutAccessibilityNextCopiesAndRemoves() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            harness.mac.hasAccessibility = false
            await harness.queue.pasteNext()
            #expect(harness.written == ["a"] && harness.presses == 0)
            #expect(harness.texts == ["b"] && harness.notices == [.copied])
        }
    }

    /// They would replace it before the user could paste it.
    @Test func afterACopyThePressesInLineDoNothing() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            harness.mac.hasAccessibility = false
            harness.queue.press()
            await harness.queue.press().value
            #expect(harness.written == ["a"] && harness.texts == ["b"])
            // This one comes after the notice.
            await harness.queue.pasteNext()
            #expect(harness.written == ["a", "b"])
        }
    }

    @Test(arguments: [true, false]) func allTextsGoTogether(hasAccessibility: Bool) async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            harness.mac.hasAccessibility = hasAccessibility
            #expect(harness.queue.refusal == nil)
            await harness.queue.pasteAll()
            #expect(harness.written == ["a\nb"] && harness.presses == (hasAccessibility ? 1 : 0))
            #expect(harness.queue.entries.isEmpty)
            #expect(harness.notices == (hasAccessibility ? [] : [.copied]))
        }
    }

    @Test func aMixThatCannotBePastedKeepsTheQueue() async throws {
        try await Harness.run { harness async throws in
            harness.mac.hasAccessibility = false
            harness.queue.isOpen = true
            try await harness.add(StoreHarness.picture(), Clips.text("a"))
            #expect(harness.queue.refusal == .needsAccessibility)
            await harness.queue.pasteAll()
            #expect(harness.queue.entries.count == 2 && harness.mac.log.isEmpty)
            #expect(harness.notices == [.needsAccessibility])
            // macOS doesn't tell when that changes.
            (harness.mac.hasAccessibility, harness.mac.hasSecureInput) = (true, true)
            harness.mac.fire(2)
            #expect(harness.queue.refusal == .notTogether)
            harness.mac.hasSecureInput = false
            harness.mac.fire(2)
            #expect(harness.queue.refusal == nil)
        }
    }

    @Test func itAsksOnlyWhileTheAnswerShows() async throws {
        try await Harness.run { harness async throws in
            var isAsking: Bool { harness.mac.tickers.contains { $0.interval == 2 } }
            try await harness.add(StoreHarness.picture(), Clips.text("a"))
            #expect(!isAsking)
            harness.queue.isOpen = true
            #expect(isAsking)
            harness.queue.remove(try harness.entry(0).id)
            #expect(!isAsking)
            try await harness.add(StoreHarness.picture())
            #expect(isAsking)
            harness.queue.isOpen = false
            #expect(!isAsking)
        }
    }

    // MARK: All of a mix

    @Test func aMixIsPastedOneAfterAnother() async throws {
        try await Harness.run { harness async throws in
            try await harness.add(Clips.text("a"), StoreHarness.picture(), Clips.text("b"), Clips.text("c"))
            #expect(harness.queue.refusal == nil)
            await harness.queue.pasteAll()
            #expect(harness.written == ["a", "", "b\nc"] && harness.presses == 3)
            #expect(harness.queue.entries.isEmpty)
        }
    }

    @Test func aStoppedPasteAllKeepsTheRest() async throws {
        try await Harness.run { harness async throws in
            try await harness.add(Clips.text("a"), StoreHarness.picture(), Clips.text("b"))
            harness.mac.onPress = { harness.mac.front = 777 }
            await harness.queue.pasteAll()
            #expect(harness.presses == 1)
            #expect(harness.queue.entries.map(\.clip.kind) == [.image, .text])
        }
    }

    /// Also one that is cleared, as its rows are gone.
    @Test(arguments: [true, false]) func turningItOffStopsPasteAll(isClearing: Bool) async throws {
        try await Harness.run { harness async throws in
            try await harness.add(Clips.text("a"), StoreHarness.picture(), Clips.text("b"))
            harness.mac.onPress = {
                if isClearing { harness.queue.clear() } else { harness.tool.isEnabled = false }
            }
            await harness.queue.pasteAll()
            #expect(harness.presses == 1 && harness.queue.entries.isEmpty)
            // Nothing of it is left to hold up what comes later.
            harness.mac.onPress = {}
            harness.tool.isEnabled = true
            try await harness.add(Clips.text("c"))
            await harness.queue.pasteNext()
            #expect(harness.written.last == "c" && harness.queue.entries.isEmpty)
        }
    }

    /// What was copied after the press has yet to be seen by the user.
    @Test func allAreThoseThatWereThere() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            let pasting = harness.queue.press(all: true)
            try await harness.add(Clips.text("c"))
            await pasting.value
            #expect(harness.written == ["a\nb"] && harness.texts == ["c"])
        }
    }

    // MARK: What fails

    @Test func aPasteThatFailsKeepsTheItem() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            harness.mac.takesItems = false
            harness.queue.press()
            await harness.queue.press().value
            #expect(harness.texts == ["a", "b"] && harness.notices == [.failed])
        }
    }

    @Test func whatAnotherAppCopiesMeanwhileStays() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.mac.keysAreDown = true
            harness.mac.whileWaiting = { _ in
                harness.mac.copy("another app's")
                harness.mac.keysAreDown = false
                harness.mac.whileWaiting = { _ in }
            }
            await harness.queue.pasteNext()
            #expect(harness.presses == 0 && harness.texts == ["a"])
        }
    }

    /// The disk they are on may come back.
    @Test func filesThatAreGoneStay() async throws {
        try await Harness.run { harness async throws in
            let clip = try await Clips.withFiles(["a.txt"]) { try Clips.files($0) }
            try await harness.add(clip, Clips.text("b"))
            await harness.queue.pasteNext()
            #expect(harness.queue.entries.count == 2 && harness.mac.log.isEmpty)
            #expect(harness.notices == [.filesGone])
            await harness.queue.pasteAll()
            #expect(harness.written == ["b"])
            #expect(harness.queue.entries.map(\.clip.kind) == [.files])
            #expect(harness.notices == [.filesGone, .filesGone])
        }
    }

    // MARK: With the panel

    /// A copy of a file item whose files aren't found before the returned task's `hang` ends.
    private func slowCopy(in harness: Harness, _ body: (Task<Void, Never>, Hang) async throws -> Void) async throws {
        try await Clips.withFiles(["slow.txt"]) { files in
            let hang = Hang()
            let model = harness.panel.model
            model.findFiles = { await hang.wait(for: $0) }
            let clip = try await harness.store.store.save(Clips.files(files))
            await harness.panel.open()
            #expect(await waitUntil { hang.count == 1 })
            let copying = Task { await model.perform(.copy, on: [clip.id]) }
            #expect(await waitUntil { hang.count == 2 })
            try await body(copying, hang)
        }
    }

    @Test func aSlowCopyFromThePanelDoesNotReplaceWhatWasPasted() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            try await slowCopy(in: harness) { copying, hang in
                await harness.queue.pasteNext()
                hang.letGo()
                await copying.value
            }
            #expect(harness.mac.written.count == 1 && harness.written == ["a"])
            // It wasn't copied after all.
            #expect(harness.queue.entries.isEmpty)
        }
    }

    @Test func aCopyInThePanelAfterThePressWins() async throws {
        try await Harness.run { harness async throws in
            try await harness.panel.open(with: "a", "b")
            let (model, gate) = (harness.panel.model, Gate())
            let id = try harness.panel.id("b")
            try await Clips.withFiles(["x.txt"]) { files in
                try await harness.add(try Clips.files(files))
                harness.queue.findFiles = { content in
                    await gate.wait()
                    return ClipJoiner.urls(of: content)
                }
                let pasting = harness.queue.press()
                #expect(await waitUntil { gate.waiting == 1 })
                await model.perform(.copy, on: [id])
                gate.open()
                await pasting.value
            }
            #expect(harness.written == ["b"] && harness.queue.entries.count == 1)
        }
    }

    /// The app has to have read the one before the clipboard gets the other.
    @Test func itWaitsForWhatThePanelPasted() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            await harness.panel.open()
            await harness.panel.model.perform(.paste)
            let pasted = harness.mac.time
            await harness.queue.pasteNext()
            #expect(pasted.duration(to: harness.mac.time) >= .milliseconds(300))
            #expect(harness.written == ["b", "a"] && harness.presses == 2)
            let next = harness.mac.time
            await harness.panel.open()
            await harness.panel.model.perform(.paste)
            #expect(next.duration(to: harness.mac.time) >= .milliseconds(300) && harness.presses == 3)
        }
    }
}
