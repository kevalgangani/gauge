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
}
