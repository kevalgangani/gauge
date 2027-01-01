import Foundation
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// What is known of a clearing that Gauge didn't live to finish, and for how long it is owed.
extension ClipErasingTests {
    private func owesClearing(_ harness: Harness) throws -> Int64? {
        try harness.database().scalarInteger(ClipSchema.owesClearing)
    }

    /// Clears, and stops before the rewrite.
    private func clearHalfway(_ harness: Harness) async throws {
        let request = await harness.store.interrupter.request()
        harness.store.interruptCleaning()
        try await harness.store.clear(since: request)
        #expect(try owesClearing(harness) != nil)
    }

    /// Gauge ended after the user had asked, and before anything was deleted. What was saved since stays.
    @Test func aClearingThatNeverBeganIsCarriedOut() async throws {
        try await Harness.run { harness in
            let pinned = try await harness.save("pinned").id
            try await harness.store.setPinned(true, [pinned])
            try await harness.save("SECRETWORD")
            try harness.noteClearing()
            try await harness.save("new")
            let again = try await harness.reopened()
            #expect(try await harness.list() == ["new", "pinned"])
            #expect(await again.isClearingOwed)
            try await again.finishClearing()
            #expect(try owesClearing(harness) == nil)
            #expect(!harness.files.hasClearing)
            #expect(try !harness.isOnDisk("SECRETWORD"))
            try harness.expectSoundIndex()
        }
    }

    /// It was deleted already, so what the user let go of since isn't taken for a part of it.
    @Test(arguments: [false, true]) func aClearingIsCarriedOutOnce(endsRightAfter: Bool) async throws {
        try await Harness.run { harness in
            let pinned = try await harness.save("pinned").id
            try await harness.store.setPinned(true, [pinned])
            try await harness.save("SECRETWORD")
            try await clearHalfway(harness)
            #expect(harness.files.hasClearing)
            #expect(harness.files.clearing == nil)
            if endsRightAfter {
                // Before the file could say so.
                let database = try harness.database()
                let identity = try #require(try database.scalarInteger(ClipSchema.identity))
                let number = try #require(try database.scalarInteger(ClipSchema.lastClearing))
                try harness.files.noteClearing(ClipFiles.Clearing(database: identity, number: number, highest: 9))
            }
            try await harness.store.setPinned(false, [pinned])
            let again = try await harness.reopened()
            #expect(try await harness.list() == ["pinned"])
            try await again.finishClearing()
            #expect(try await harness.list() == ["pinned"])
            #expect(!harness.files.hasClearing)
        }
    }

    @Test func aFinishedOrFailedClearingLeavesNoNote() async throws {
        try await Harness.run { harness in
            try await harness.store.clear()
            #expect(!harness.files.hasClearing)
            try await harness.save("a")
            try await harness.store.clear()
            #expect(!harness.files.hasClearing)
            // The user is told that it failed, so nothing is deleted later.
            try await harness.save("b")
            let writer = try harness.database()
            try writer.execute("BEGIN IMMEDIATE")
            await #expect(throws: ClipStoreError.self) { try await harness.store.clear() }
            try writer.execute("ROLLBACK")
            #expect(!harness.files.hasClearing)
            _ = try await harness.reopened()
            #expect(try await harness.list() == ["b"])
        }
    }

    /// Nothing is written through a link, and only the user can read the note.
    @Test func theNoteIsAFileOfItsOwn() async throws {
        try await Harness.run { harness in
            let note = harness.directory.appending(path: "Clipboard.clearing")
            let other = harness.parent.appending(path: "other")
            try Data("other".utf8).write(to: other)
            try FileManager.default.createSymbolicLink(at: note, withDestinationURL: other)
            #expect(!harness.files.hasClearing)
            try await harness.save("a")
            try await clearHalfway(harness)
            #expect(harness.files.hasClearing)
            #expect(try Data(contentsOf: other) == Data("other".utf8))
            let attributes = try FileManager.default.attributesOfItem(atPath: note.path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
        }
    }

    @Test func finishingDeletesANewerHistoryAndLostFilesToo() async throws {
        try await Harness.run { harness in
            try await harness.save("a")
            try await clearHalfway(harness)
            let newer = harness.directory.appending(path: ClipStore.unsupportedFolderName)
            try FileManager.default.createDirectory(at: newer, withIntermediateDirectories: true)
            let lost = harness.files.url(of: try harness.files.write(Data([1]), to: .blobs))
            try await harness.store.finishClearing()
            #expect(!FileManager.default.fileExists(atPath: newer.path))
            #expect(!FileManager.default.fileExists(atPath: lost.path))
        }
    }

    /// It failed for lack of room, and the next try gave way: that is no failure, so it needn't wait for the hour.
    @Test(arguments: [false, true]) func givingWayAfterAFailureIsNoFailure(hasBegun: Bool) async throws {
        try await Harness.run { harness in
            let store = harness.store
            try await harness.save("a")
            harness.setFreeSpace(StoreHarness.tooLittleToRewrite)
            try await store.clear()
            #expect(await !store.isClearingOwed)
            harness.setFreeSpace()
            harness.wait(3_600)
            let request = await store.interrupter.request()
            if hasBegun {
                harness.whenAskedForSpace { store.interruptCleaning() }
            } else {
                store.interruptCleaning()
            }
            try await store.clean(keepsFor: nil, limit: .max, since: request)
            harness.whenAskedForSpace {}
            #expect(try owesClearing(harness) != nil)
            #expect(await store.isClearingOwed)
            try await store.finishClearing()
            #expect(try owesClearing(harness) == nil)
        }
    }

    @Test func itIsKnownForHowLongAClearingIsOwed() async throws {
        try await Harness.run { harness in
            let store = harness.store
            try await harness.save("a")
            #expect(store.clearingAge == nil)
            try await clearHalfway(harness)
            harness.wait(300)
            #expect(store.clearingAge == 300)
            // Another one doesn't begin anew.
            try await harness.save("b")
            try await clearHalfway(harness)
            #expect(store.clearingAge == 301)
            let again = try await harness.reopened()
            #expect(again.clearingAge == 301)
            try await again.finishClearing()
            #expect(again.clearingAge == nil)
        }
    }

    /// It is about the history that is moved aside, and must not delete anything of the new one, or the moved one.
    @Test func theNoteOfANewerHistoryGoesWithIt() async throws {
        try await Harness.run { harness in
            try await harness.save("a")
            try harness.noteClearing()
            let clearing = try #require(harness.files.clearing)
            try harness.database().execute("PRAGMA user_version = 99")
            await harness.store.close()
            _ = try await harness.reopened()
            #expect(!harness.files.hasClearing)
            let moved = harness.directory.appending(path: ClipStore.unsupportedFolderName)
            #expect(ClipFiles(directory: moved).clearing == clearing)
        }
    }
}
