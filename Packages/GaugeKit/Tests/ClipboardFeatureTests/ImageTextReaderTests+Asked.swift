import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// The text in a picture that the user asks for.
extension ImageTextReaderTests {
    /// The key is pressed again while the first press is worked on.
    @Test func severalWhoAskForOnePictureShareOneReading() async throws {
        try await Harness.run { harness in
            harness.settings.readsImages = false
            let (first, second) = (try await harness.save(1), try await harness.save(2))
            harness.reading.isSlow = true
            harness.reading.texts = ["one", "two"]
            let asking = (1...3).map { _ in Task { await harness.reader.readNow(first) } }
            try #require(await waitUntil { harness.reading.running == 1 })
            // Another picture doesn't wait for that one.
            let other = Task { await harness.reader.readNow(second) }
            try #require(await waitUntil { harness.reading.running == 2 })
            harness.reading.isSlow = false
            for task in asking { #expect(await task.value == "one") }
            #expect(await other.value == "two" && harness.reading.given.count == 2)
            // Once it is done, a new one begins.
            #expect(await harness.reader.readNow(first) == "two" && harness.reading.given.count == 3)
        }
    }

    /// As on a full disk. Only the text is asked for.
    @Test func aTextThatCannotBeSavedIsGivenAllTheSame() async throws {
        try await Harness.run { harness in
            harness.power.isLow = true
            let id = try await harness.save()
            try harness.store.database().execute(
                "CREATE TRIGGER full BEFORE UPDATE ON clips BEGIN SELECT RAISE(ABORT, 'full'); END")
            #expect(await harness.reader.readNow(id) == "words")
            #expect(try await harness.text(id) == nil)
        }
    }
}
