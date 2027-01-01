import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins when the text in a picture is looked for, what is saved of it, and that nothing of the picture is left behind.
@MainActor
@Suite struct ImageTextReaderTests {
    typealias Harness = ImageTextHarness

    // MARK: Which pictures

    @Test func oneAtATime() async throws {
        try await Harness.run { harness in
            var ids: [Int64] = []
            for gray in UInt8(1)...3 { ids.append(try await harness.save(gray)) }
            harness.reading.texts = ["newest", "middle", "oldest"]
            // Asked for from all sides.
            harness.reader.apply()
            async let first: Void = harness.reader.wake()
            async let second: Void = harness.reader.wake()
            _ = await (first, second)
            #expect(harness.reading.mostAtOnce == 1)
            #expect(harness.reading.given.count == 3)
            #expect(try await harness.texts() == ["newest", "middle", "oldest"])
            #expect(try await harness.store.store.count(.all, kind: nil, matching: "middle") == 1)
            await harness.reader.wake()
            #expect(harness.reading.given.count == 3)
        }
    }

    @Test func whatIsCopiedMeanwhileComesNext() async throws {
        try await Harness.run { harness in
            try await harness.save(1)
            try await harness.save(2)
            harness.reading.isSlow = true
            harness.reading.texts = ["second", "third", "first"]
            harness.reader.apply()
            try #require(await waitUntil { harness.reading.running == 1 })
            try await harness.save(3)
            harness.reading.isSlow = false
            await harness.reader.wake()
            #expect(try await harness.texts() == ["third", "second", "first"])
        }
    }

    @Test func smallPicturesAreLeftOut() async throws {
        try await Harness.run { harness in
            let read = try await harness.save(width: 32, height: 32)
            let narrow = try await harness.save(width: 31, height: 32)
            let low = try await harness.save(width: 32, height: 31)
            await harness.reader.wake()
            #expect(harness.reading.given.count == 1)
            #expect(try await harness.text(read) == "words")
            #expect(try await harness.text(narrow) == nil)
            #expect(try await harness.text(low) == nil)
        }
    }

    @Test func hiddenPicturesAreLeftOutUntilTheyAreShown() async throws {
        try await Harness.run { harness in
            try await harness.save(1)
            let hidden = try await harness.save(2, isSecret: true)
            await harness.reader.wake()
            #expect(harness.reading.given.count == 1)
            #expect(try await harness.text(hidden) == nil)
            try await harness.store.store.stopHiding(hidden)
            await harness.reader.wake()
            #expect(try await harness.text(hidden) == "words")
        }
    }

    /// No process is started for what isn't a picture.
    @Test func whatIsNoPictureHasNoText() async throws {
        try await Harness.run { harness in
            let id = try await harness.store.store.save(StoreHarness.picture()).id
            await harness.reader.wake()
            #expect(harness.reading.given.isEmpty)
            #expect(try await harness.text(id) == "")
        }
    }

    // MARK: When

    @Test func itWaitsInLowPowerMode() async throws {
        try await Harness.run { harness in
            harness.power.isLow = true
            let id = try await harness.save()
            harness.reader.apply()
            await harness.reader.wake()
            #expect(harness.reading.given.isEmpty)
            harness.reading.isSlow = true
            harness.setLowPower(false)
            try #require(await waitUntil { harness.reading.running == 1 })
            // It stops what runs, which is no failure.
            harness.setLowPower(true)
            await harness.reader.wake()
            #expect(harness.reading.stopped == 1)
            #expect(try await harness.text(id) == nil)
            harness.reading.isSlow = false
            harness.setLowPower(false)
            await harness.reader.wake()
            #expect(try await harness.text(id) == "words")
        }
    }

    @Test func pausedItOnlyFinishesWhatItReads() async throws {
        try await Harness.run { harness in
            try await harness.save(1)
            try await harness.save(2)
            harness.reading.isSlow = true
            harness.reader.apply()
            try #require(await waitUntil { harness.reading.running == 1 })
            harness.reader.isPaused = true
            harness.reading.isSlow = false
            await harness.reader.wake()
            #expect(try await harness.texts() == ["words", nil])
            harness.reader.isPaused = false
            await harness.reader.wake()
            #expect(try await harness.texts() == ["words", "words"])
        }
    }

    @Test func turningTheToolOffStopsItAndKeepsTheTexts() async throws {
        try await Harness.run { harness in
            try await harness.save(1)
            await harness.reader.wake()
            let id = try await harness.save(2)
            harness.reading.isSlow = true
            harness.reader.apply()
            try #require(await waitUntil { harness.reading.running == 1 })
            harness.settings.isEnabled = false
            try #require(await waitUntil { harness.reading.stopped == 1 })
            await harness.reader.wake()
            #expect(try await harness.texts() == [nil, "words"])
            #expect(harness.reading.given.count == 2)
            harness.reading.isSlow = false
            harness.settings.isEnabled = true
            #expect(await waitUntil { harness.reading.given.count == 3 })
            await harness.reader.wake()
            #expect(try await harness.text(id) == "words")
        }
    }

    @Test func quittingStopsIt() async throws {
        try await Harness.run { harness in
            let id = try await harness.save()
            harness.reading.isSlow = true
            harness.reader.apply()
            try #require(await waitUntil { harness.reading.running == 1 })
            await harness.reader.flush()
            #expect(harness.reading.running == 0 && harness.reading.stopped == 1)
            #expect(harness.leftFiles().isEmpty)
            harness.reader.apply()
            await harness.reader.wake()
            #expect(harness.reading.given.count == 1)
            #expect(try await harness.text(id) == nil)
        }
    }

    // MARK: Turning it off

    @Test func turnedOffTheTextsAreDeleted() async throws {
        try await Harness.run { harness in
            try await harness.save(1)
            await harness.reader.wake()
            try await harness.save(2)
            harness.reading.isSlow = true
            // What comes after all is not saved either.
            harness.reading.ignoresStops = true
            harness.reader.apply()
            try #require(await waitUntil { harness.reading.running == 1 })
            harness.settings.readsImages = false
            try #require(await waitUntil { harness.reading.stopped == 1 })
            await harness.reader.wake()
            #expect(try await harness.texts() == [nil, nil])
            #expect(try await harness.store.store.count(.all, kind: nil, matching: "words") == 0)
            #expect(harness.reading.given.count == 2)
            harness.reading.isSlow = false
            harness.settings.readsImages = true
            #expect(await waitUntil { harness.reading.given.count == 4 })
            await harness.reader.wake()
            #expect(try await harness.texts() == ["words", "words"])
        }
    }

    /// The setting was turned off, and Gauge quit before the texts were gone.
    @Test func textsThatWereLeftAreDeletedAtTheStart() async throws {
        try await Harness.run { harness in
            let id = try await harness.save()
            try await harness.store.store.setImageText("left", id)
            harness.settings.readsImages = false
            harness.settings.isEnabled = false
            harness.reader.apply()
            await harness.reader.wake()
            #expect(try await harness.text(id) == "left")
            harness.settings.isEnabled = true
            harness.reader.apply()
            await harness.reader.wake()
            #expect(try await harness.text(id) == nil)
        }
    }

    // MARK: What is saved

    @Test func aFailureIsNotTriedForever() async throws {
        try await Harness.run { harness in
            let id = try await harness.save()
            harness.reading.texts = [nil]
            await harness.reader.wake()
            await harness.reader.wake()
            #expect(try await harness.text(id) == "")
            #expect(harness.reading.given.count == 1)
        }
    }

    /// One whose file can't be read doesn't keep those behind it waiting.
    @Test func aPictureThatCannotBeReadIsPassedOver() async throws {
        try await Harness.run { harness in
            let first = try await harness.save()
            // Too large for the table: its data is in a file.
            let noise = (0..<400 * 400).map { _ in UInt8.random(in: 0...255) }
            let second = try await harness.store.store.save(Harness.picture(of: noise, width: 400, height: 400)).id
            let name = try #require(try harness.store.files("Blobs").first)
            let file = harness.store.directory.appending(path: "Blobs/\(name)")
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            await harness.reader.wake()
            #expect(try await harness.text(second) == "")
            #expect(try await harness.text(first) == "words")
            #expect(harness.reading.given.count == 1)
        }
    }

    @Test func whatWasDeletedMeanwhileStaysDeleted() async throws {
        try await Harness.run { harness in
            let id = try await harness.save()
            let store = harness.store.store
            harness.reading.whileReading = { try? await store.delete([id]) }
            await harness.reader.wake()
            #expect(harness.reading.given.count == 1)
            #expect(try await store.count(.all, kind: nil, matching: "") == 0)
            #expect(try await store.count(.all, kind: nil, matching: "words") == 0)
        }
    }

    @Test func theTemporaryFileIsDeleted() async throws {
        try await Harness.run { harness in
            // A crash left this.
            try FileManager.default.createDirectory(at: harness.folder, withIntermediateDirectories: true)
            try Data([1]).write(to: harness.folder.appending(path: "left"))
            harness.reader.apply()
            #expect(harness.leftFiles().isEmpty)
            for gray in UInt8(1)...2 { try await harness.save(gray) }
            harness.reading.texts = [nil, "words"]
            await harness.reader.wake()
            let given = harness.reading.given
            #expect(given.map(\.data) == [2, 1].map { try? Harness.picture($0).forms.first?.data })
            #expect(given.allSatisfy { $0.mode == 0o600 && $0.folderMode == 0o700 })
            #expect(given.allSatisfy { $0.file.deletingLastPathComponent().path == harness.folder.path })
            #expect(Set(given.map(\.file)).count == 2)
            #expect(harness.leftFiles().isEmpty)
        }
    }

    /// Without room for the file nobody looked, and it isn't tried again and again.
    @Test func withoutATemporaryFileItWaitsForTheNextTime() async throws {
        try await Harness.run { harness in
            harness.reader.apply()
            let id = try await harness.save()
            // A file, where no folder can be made.
            try Data().write(to: harness.store.parent.appending(path: "Temporary"))
            await harness.reader.wake()
            #expect(harness.reading.given.isEmpty)
            #expect(try await harness.text(id) == nil)
            try FileManager.default.removeItem(at: harness.store.parent.appending(path: "Temporary"))
            await harness.reader.wake()
            #expect(try await harness.text(id) == "words")
        }
    }
}
