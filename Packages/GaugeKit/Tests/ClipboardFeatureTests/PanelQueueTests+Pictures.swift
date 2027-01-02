import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Copying the text of a picture, with the whole tool.
extension PanelQueueTests {
    /// Nobody has looked at it yet, as while the Mac saves power, or with that turned off.
    @Test(arguments: [true, false]) func theTextOfAPictureIsReadWhenItIsAskedFor(isKept: Bool) async throws {
        try await run { harness in
            harness.window.harness.settings.readsImages = isKept
            await harness.tool.imageText?.wake()
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.texts = ["found"]
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.window.harness.written == ["found"])
            await harness.tool.imageText?.wake()
            #expect(try await harness.store.store.clip(id)?.imageText == (isKept ? "found" : nil))
            #expect(harness.model.problem == nil)
        }
    }

    /// The setting says that no text is kept then.
    @Test func turnedOffMeanwhileNoTextIsKept() async throws {
        try await run { harness in
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            let settings = harness.window.harness.settings
            harness.reading.whileReading = { settings.readsImages = false }
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.window.harness.written == ["words"])
            await harness.tool.imageText?.wake()
            #expect(try await harness.store.store.clip(id)?.imageText == nil)
        }
    }

    @Test func aPictureWithoutTextSaysSo() async throws {
        try await run { harness in
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.texts = [""]
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.window.harness.written.isEmpty && harness.model.problem == .action)
        }
    }

    /// It was deleted while it was read.
    @Test func theTextOfADeletedPictureIsNotCopied() async throws {
        try await run { harness in
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.whileReading = { try? await harness.store.store.delete([id]) }
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.reading.given.count == 1 && harness.window.harness.written.isEmpty)
            #expect(harness.model.problem == .action)
        }
    }

    /// Gauge doesn't wait for it when it quits.
    @Test func quittingEndsTheReading() async throws {
        try await run { harness in
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.isSlow = true
            let copying = Task { await harness.model.perform(.copyImageText, on: [id]) }
            #expect(await waitUntil { harness.reading.running == 1 })
            await harness.tool.flush()
            #expect(harness.reading.running == 0 && harness.reading.stopped == 1)
            await copying.value
            #expect(harness.window.harness.written.isEmpty)
        }
    }

    /// The same while its text waits for a paste to be over.
    @Test func thePictureCanBeDeletedWhileItsTextWaits() async throws {
        try await run { harness in
            let (mac, store) = (harness.window.harness.mac, harness.store.store)
            let id = try await store.save(ImageTextHarness.picture()).id
            try await harness.open()
            try await store.setImageText("words", id)
            #expect(await waitUntil { harness.model.clips.first?.imageText == "words" })
            // Gauge writes only once it has read this.
            mac.copy("new")
            mac.whileWaiting = { duration in
                guard duration == Recorder.delay else { return }
                try? await store.delete([id])
                _ = await waitUntil { harness.model.clips.allSatisfy { $0.id != id } }
                for _ in 0..<50 { await Task.yield() }
            }
            await harness.model.perform(.copyImageText, on: [id])
            #expect(harness.window.harness.written.isEmpty && harness.model.problem == .action)
        }
    }

    /// As for files that are looked for: after half a second, until it is done.
    @Test(arguments: [true, false]) func aReadingThatTakesAWhileSaysSo(isSlow: Bool) async throws {
        try await run { harness in
            let (mac, requests) = (harness.window.harness.mac, harness.window.harness.requests)
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            var (waits, isOver) = (0, false)
            mac.whileWaiting = { duration in
                guard duration == FileLookup.quietTime else { return }
                waits += 1
                while !isOver, !Task.isCancelled { await Task.yield() }
            }
            harness.reading.isSlow = true
            let copying = Task { await harness.model.perform(.copyImageText, on: [id]) }
            #expect(await waitUntil { harness.reading.running == 1 && waits == 1 })
            #expect(!requests.saysItLooks)
            if isSlow {
                isOver = true
                #expect(await waitUntil { requests.lasting == .lookingForText })
            }
            harness.reading.isSlow = false
            await copying.value
            #expect(harness.window.harness.written == ["words"] && !requests.saysItLooks)
            #expect(requests.searches == (isSlow ? 1 : 0) && requests.notices.isEmpty)
        }
    }

    /// Whoever was told to wait learns that nothing came of it: something else was copied, or there is no text and the
    /// panel, which would say it, is closed.
    @Test(arguments: [true, false]) func theEndOfALongReadingIsSaid(isCopy: Bool) async throws {
        try await run { harness in
            let requests = harness.window.harness.requests
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open()
            harness.reading.isSlow = true
            harness.reading.texts = [isCopy ? "words" : ""]
            let copying = Task { await harness.model.perform(.copyImageText, on: [id]) }
            #expect(await waitUntil { harness.reading.running == 1 && requests.saysItLooks })
            if isCopy { harness.window.harness.mac.copy("new") } else { harness.panel.close() }
            harness.reading.isSlow = false
            await copying.value
            #expect(harness.window.harness.written.isEmpty && requests.notices == [.failed] && !requests.saysItLooks)
        }
    }

    /// Something was copied that the user asked for later: the same text, or another card. Then nothing has failed, and
    /// that the picture had no text is of no use any more.
    @Test(arguments: [
        (isSame: true, isClosed: true, text: "words"), (true, false, "words"), (false, true, "words"),
        (false, false, "words"), (false, true, ""), (false, false, ""),
    ]) func aLongReadingThatIsOvertakenSaysNothing(isSame: Bool, isClosed: Bool, text: String) async throws {
        try await run { harness in
            let requests = harness.window.harness.requests
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open(with: "other")
            harness.reading.isSlow = true
            harness.reading.texts = [text]
            let first = Task { await harness.model.perform(.copyImageText, on: [id]) }
            #expect(await waitUntil { harness.reading.running == 1 && requests.saysItLooks })
            let other = try harness.id("other")
            let (action, wanted): (PanelAction, _) = isSame ? (.copyImageText, id) : (.copy, other)
            let second = Task { await harness.model.perform(action, on: [wanted]) }
            if isSame {
                for _ in 0..<50 { await Task.yield() }
            } else {
                await second.value
            }
            if isClosed { harness.panel.close() }
            harness.reading.isSlow = false
            await first.value
            await second.value
            // The same text may be there twice.
            #expect(Set(harness.window.harness.written) == [isSame ? "words" : "other"])
            #expect(requests.notices.isEmpty && !requests.saysItLooks && harness.model.problem == nil)
        }
    }

    /// The queue's files are looked for too, and that is said last. Then the tool is turned off, or only the queue's
    /// wait ends: what is still looked for is said again, and nothing once that is over.
    @Test func theNoticeEndsWithTheLastSearch() async throws {
        try await run { harness in
            let paster = harness.model.paster
            let requests = harness.window.harness.requests
            paster.noteSearch(true, .lookingForText)
            paster.noteSearch(true, .lookingForFiles)
            #expect(requests.lasting == .lookingForFiles)
            let end = Task {
                while !Task.isCancelled { await Task.yield() }
                paster.noteSearch(false, .lookingForFiles)
            }
            end.cancel()
            await end.value
            #expect(requests.lasting == .lookingForText)
            paster.noteSearch(false, .lookingForText)
            #expect(!requests.saysItLooks && requests.notices.isEmpty)
        }
    }

    /// The same as it comes about: a picture's text and the queue's files are looked for when the tool is turned off.
    @Test func turnedOffTheNoticeGoesAtTheEndOfTheReading() async throws {
        try await run { harness in
            let (mac, requests) = (harness.window.harness.mac, harness.window.harness.requests)
            let hang = Hang()
            defer { hang.letGo() }
            let id = try await harness.store.store.save(ImageTextHarness.picture()).id
            try await harness.open(with: "other")
            harness.reading.isSlow = true
            let reading = Task { await harness.model.perform(.copyImageText, on: [id]) }
            #expect(await waitUntil { requests.lasting == .lookingForText })
            harness.queue.files.find = { content, _ in await hang.wait(for: content) }
            var steps = 0
            mac.passesDiskTime = true
            mac.whileWaiting = { duration in
                guard duration == FileLookup.step else { return }
                steps += 1
                // The user is told, and the disk isn't given up.
                while steps > 2, !Task.isCancelled { await Task.yield() }
            }
            harness.queue.add([try await harness.store.store.save(MadeUpDisks.item(1))])
            harness.queue.press()
            #expect(await waitUntil { requests.lasting == .lookingForFiles })
            harness.tool.isEnabled = false
            #expect(await waitUntil { requests.lasting != .lookingForFiles })
            harness.reading.isSlow = false
            await reading.value
            #expect(await waitUntil { !requests.saysItLooks })
        }
    }
}
