import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What is saved of a picture's text, also when something fails, and what is left of the picture.
extension ImageTextReaderTests {
    /// The process dies at one picture each time. Those behind it are read in the same round.
    @Test func aFailureIsNotTriedForever() async throws {
        try await Harness.run { harness in
            for gray in UInt8(1)...4 { try await harness.save(gray) }
            harness.reading.deadly = [try data(3)]
            await harness.reader.wake()
            #expect(harness.reading.given.map(\.data) == [try data(4), try data(3), try data(2), try data(1)])
            #expect(try await harness.texts() == ["words", nil, "words", "words"])
            await harness.reader.wake()
            #expect(try await harness.texts() == ["words", nil, "words", "words"])
            await harness.reader.wake()
            #expect(try await harness.texts() == ["words", "", "words", "words"])
            await harness.reader.wake()
            #expect(harness.reading.given.count == 6)
        }
    }

    /// Two in a row say that something is wrong with the Mac, and nothing about the pictures.
    @Test func twoFailuresInARowEndTheRoundAndDoNotCount() async throws {
        try await Harness.run { harness in
            for gray in UInt8(1)...3 { try await harness.save(gray) }
            harness.reading.deadly = [try data(1), try data(2), try data(3)]
            for count in 1...4 {
                await harness.reader.wake()
                // The newest first, each time.
                #expect(harness.reading.given.map(\.data).suffix(2) == [try data(3), try data(2)])
                #expect(harness.reading.given.count == 2 * count)
            }
            #expect(try await harness.texts() == [nil, nil, nil])
            // None of those counted: it takes three more.
            harness.reading.deadly = [try data(3)]
            for _ in 1...2 {
                await harness.reader.wake()
                #expect(try await harness.texts() == [nil, "words", "words"])
            }
            await harness.reader.wake()
            #expect(try await harness.texts() == ["", "words", "words"])
        }
    }

    /// What nobody had to look at says nothing of the process.
    @Test func whatIsKnownWithoutTheProcessCountsNothing() async throws {
        try await Harness.run { harness in
            try await harness.save(1)
            _ = try await harness.store.store.save(StoreHarness.picture())
            try await harness.save(3)
            harness.reading.deadly = [try data(1), try data(3)]
            await harness.reader.wake()
            #expect(try await harness.texts() == [nil, "", nil])
            harness.reading.deadly = [try data(3)]
            for _ in 1...2 {
                await harness.reader.wake()
                #expect(try await harness.texts() == [nil, "", "words"])
            }
            await harness.reader.wake()
            #expect(try await harness.texts() == ["", "", "words"])
        }
    }

    /// The tool and its settings both tell the reader, and it may still be busy with ending the last round. All that is
    /// one reason to look.
    @Test func turningTheToolOnIsOneTry() async throws {
        try await Harness.run { harness in
            try await harness.save()
            harness.reading.texts = [nil]
            harness.reading.isSlow = true
            harness.reader.apply()
            #expect(await waitUntil { harness.reading.running == 1 })
            harness.reading.isSlow = false
            harness.settings.isEnabled = false
            harness.reader.apply()
            harness.settings.isEnabled = true
            harness.reader.apply()
            #expect(await waitUntil { harness.reading.given.count == 2 })
            try await Task.sleep(for: .milliseconds(100))
            // The one that was stopped, and one try.
            #expect(harness.reading.given.count == 2)
        }
    }

    /// Two that fail with one between them that is read are each at fault.
    @Test func failuresApartFromEachOtherCount() async throws {
        try await Harness.run { harness in
            for gray in UInt8(1)...3 { try await harness.save(gray) }
            harness.reading.deadly = [try data(1), try data(3)]
            await harness.reader.wake()
            #expect(harness.reading.given.count == 3)
            #expect(try await harness.texts() == [nil, "words", nil])
        }
    }

    /// What is copied later comes before one that failed, and that one before the older ones.
    @Test func afterAFailureTheNewestStillComesFirst() async throws {
        try await Harness.run { harness in
            try await harness.save(1)
            try await harness.save(2)
            harness.reading.deadly = [try data(1), try data(2)]
            await harness.reader.wake()
            harness.reading.deadly = []
            try await harness.save(3)
            await harness.reader.wake()
            #expect(harness.reading.given.map(\.data).suffix(3) == [try data(3), try data(2), try data(1)])
            #expect(try await harness.texts() == ["words", "words", "words"])
        }
    }

    private func data(_ gray: UInt8) throws -> Data { try #require(try Harness.picture(gray).forms.first?.data) }

    /// As after the app was moved while it ran. That says nothing about the pictures, however often it happens.
    @Test func withoutTheProcessNothingIsSaved() async throws {
        try await Harness.run { harness in
            for gray in UInt8(1)...3 { try await harness.save(gray) }
            harness.reading.cannotStart = true
            for count in 1...5 {
                await harness.reader.wake()
                #expect(harness.reading.startsFailed == count)
            }
            #expect(try await harness.texts() == [nil, nil, nil])
            #expect(harness.leftFiles().isEmpty)
            harness.reading.cannotStart = false
            await harness.reader.wake()
            #expect(try await harness.texts() == ["words", "words", "words"])
        }
    }

    /// The store's own trouble passes, and says nothing about the picture.
    @Test func whatTheStoreCannotGiveNowIsReadLater() async throws {
        try await Harness.run { harness in
            let id = try await harness.save()
            let database = try harness.store.database()
            try database.execute("ALTER TABLE forms RENAME TO away")
            await harness.reader.wake()
            #expect(try await harness.text(id) == nil)
            try database.execute("ALTER TABLE away RENAME TO forms")
            await harness.reader.wake()
            #expect(try await harness.text(id) == "words")
        }
    }

    /// A development build runs beside the real one, and each empties its folder at the start.
    @Test func everyAppHasAFolderOfItsOwn() {
        let name = ImageTextReader.standardFolder(bundleID: "a.b").lastPathComponent
        #expect(name.contains("a.b"))
        #expect(name != ImageTextReader.standardFolder(bundleID: "a.b.dev").lastPathComponent)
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
            harness.reading.texts = ["", "words"]
            await harness.reader.wake()
            let given = harness.reading.given
            #expect(given.map(\.data) == [2, 1].map { try? Harness.picture($0).forms.first?.data })
            #expect(given.allSatisfy { $0.mode == 0o600 && $0.folderMode == 0o700 })
            #expect(given.allSatisfy { $0.file.deletingLastPathComponent().path == harness.folder.path })
            #expect(Set(given.map(\.file)).count == 2)
            #expect(harness.leftFiles().isEmpty)
            // Also when the process dies.
            harness.reading.texts = [nil]
            try await harness.save(3)
            await harness.reader.wake()
            #expect(harness.reading.given.count == 3 && harness.leftFiles().isEmpty)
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
