import Foundation
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// What Clear History leaves undone when it gives way is done next, and doesn't wait for the hour.
extension ClipErasingTests {
    private func owes(_ harness: Harness) throws -> Bool {
        try harness.database().scalarInteger(ClipSchema.owesRewrite) != nil
    }

    /// Has the store finish a rewrite just now, and then clear "SECRETWORD" and stop before the rewrite of that.
    private func clearHalfway(_ harness: Harness) async throws {
        let store = harness.store
        try await store.delete([try await harness.save("first").id])
        try await store.clean(keepsFor: nil, limit: .max)
        #expect(try !owes(harness))
        try await harness.save("SECRETWORD")
        try await stopped(harness) { try await store.clear(since: $0) }
        #expect(try await harness.list().isEmpty)
    }

    /// Runs `body` with a request from before an interruption, so its rewrite surely doesn't begin.
    private func stopped(
        _ harness: Harness, _ body: (SQLiteInterrupter.Request) async throws -> Void
    ) async throws {
        let request = await harness.store.interrupter.request()
        harness.store.interruptCleaning()
        try await body(request)
        #expect(try owes(harness))
    }

    private func expectNothingLeft(_ harness: Harness) throws {
        #expect(try !owes(harness))
        // Only what stays for good.
        let keys = "SELECT group_concat(key, ' ') FROM (SELECT key FROM meta ORDER BY key)"
        #expect(try harness.database().scalarText(keys) == "database lastClearing")
        #expect(try !harness.isOnDisk("SECRETWORD"))
        // The index has it in small letters.
        #expect(try !harness.isOnDisk("secretword"))
        try harness.expectSoundIndex()
    }

    @Test func aStoppedClearingIsDoneByTheNextCleaning() async throws {
        try await Harness.run { harness in
            try await clearHalfway(harness)
            try await harness.store.clean(keepsFor: nil, limit: .max)
            try expectNothingLeft(harness)
            // That settled it: what is deleted now waits for the hour again.
            try await harness.store.delete([try await harness.save("later").id])
            try await harness.store.clean(keepsFor: nil, limit: .max)
            try await harness.store.finishClearing()
            #expect(try owes(harness))
        }
    }

    @Test func aClearingStoppedSeveralTimesIsStillDone() async throws {
        try await Harness.run { harness in
            try await clearHalfway(harness)
            let store = harness.store
            for _ in 0..<3 {
                try await stopped(harness) { try await store.clean(keepsFor: nil, limit: .max, since: $0) }
                try await stopped(harness) { try await store.finishClearing(since: $0) }
            }
            // Nor after a copy, when nothing is rewritten.
            try await store.clean(keepsFor: nil, limit: .max, mayRewrite: false)
            #expect(try owes(harness))
            #expect(await store.isClearingOwed)
            try await store.finishClearing()
            #expect(await !store.isClearingOwed)
            try expectNothingLeft(harness)
        }
    }

    /// The file says that it was a clearing, so it holds after a restart.
    @Test(arguments: [false, true]) func aStoppedClearingIsKnownAfterARestart(cleans: Bool) async throws {
        try await Harness.run { harness in
            try await clearHalfway(harness)
            let again = try await harness.reopened()
            #expect(await again.isClearingOwed)
            if cleans {
                try await again.clean(keepsFor: nil, limit: .max)
            } else {
                try await again.finishClearing()
            }
            try expectNothingLeft(harness)
        }
    }

    /// What was deleted one by one before is cleared with the rest.
    @Test func clearingNothingMoreStillCounts() async throws {
        try await Harness.run { harness in
            let store = harness.store
            try await store.clear()
            #expect(await !store.isClearingOwed)
            try await store.delete([try await harness.save("SECRETWORD").id])
            #expect(await !store.isClearingOwed)
            try await stopped(harness) { try await store.clear(since: $0) }
            try await store.finishClearing()
            try expectNothingLeft(harness)
        }
    }

    /// One that failed isn't tried again and again, but as before.
    @Test func aClearingWithoutRoomWaits() async throws {
        try await Harness.run { harness in
            let store = harness.store
            try await harness.save("SECRETWORD")
            harness.setFreeSpace(StoreHarness.tooLittleToRewrite)
            try await store.clear()
            harness.setFreeSpace()
            #expect(await !store.isClearingOwed)
            try await store.finishClearing()
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try owes(harness))
            harness.wait(3_600)
            try await store.clean(keepsFor: nil, limit: .max)
            try expectNothingLeft(harness)
        }
    }
}
