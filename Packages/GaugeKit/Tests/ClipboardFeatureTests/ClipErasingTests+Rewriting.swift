import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What the rewrite leaves, and when it stops or doesn't start.
extension ClipErasingTests {
    /// Numbers that are the same in each run.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }

        mutating func text(_ lengths: ClosedRange<Int>) -> String {
            String(
                (0..<Int.random(in: lengths, using: &self)).map { _ in
                    "abcdefghijklmnopqrstuvwxyz     ".randomElement(using: &self) ?? " "
                })
        }
    }

    /// So few texts that SQLite had one piece of index with marks for the deleted ones, and took it for clean.
    @Test(arguments: 1...12) func nothingIsInTheIndexAfterClearing(seed: UInt64) async throws {
        try await Harness.run { harness in
            var random = Seeded(state: seed)
            try await harness.store.clear()
            for _ in 0..<Int.random(in: 140...400, using: &random) { try await harness.save(random.text(30...80)) }
            try await harness.store.clear()
            #expect(try harness.database().scalarInteger("SELECT COUNT(*) FROM search_data WHERE id > 10") == 0)
            try harness.expectSoundIndex()
        }
    }

    /// Saves, renames, edits and deletes in any order, then some items stay.
    @Test(arguments: 1...12) func theIndexHasOnlyWhatStays(seed: UInt64) async throws {
        try await Harness.run { harness in
            var random = Seeded(state: seed)
            let store = harness.store
            var ids: [Int64] = []
            for _ in 0..<Int.random(in: 100...400, using: &random) {
                switch ids.isEmpty ? 0 : Int.random(in: 0..<10, using: &random) {
                case 0..<6: ids.append(try await harness.save(random.text(3...300)).id)
                case 6:
                    try await store.rename(ids[Int.random(in: 0..<ids.count, using: &random)], to: random.text(3...9))
                case 7:
                    let index = Int.random(in: 0..<ids.count, using: &random)
                    _ = try await store.replaceText(ids[index], with: random.text(3...3_000))
                default: try await store.delete([ids.remove(at: Int.random(in: 0..<ids.count, using: &random))])
                }
            }
            if Bool.random(using: &random) { try await store.delete(Array(ids.shuffled(using: &random).dropFirst(3))) }
            try await store.clean(keepsFor: nil, limit: .max)
            try harness.expectSoundIndex()
        }
    }

    /// Fills the store so that a rewrite takes a while. Returns how many items there are.
    private func fill(_ harness: Harness) async throws -> Int {
        for _ in 0..<12 {
            try await harness.save((0..<13_000).map { _ in UUID().uuidString }.joined(separator: " "))
        }
        try await harness.store.delete([1])
        return 11
    }

    @Test(arguments: [false, true]) func aRewriteStopsAndIsDoneLater(clears: Bool) async throws {
        try await Harness.run { harness in
            let store = harness.store
            for text in ["a", "b", "c"] { try await harness.save(text) }
            try await store.delete([1])
            let count = 2
            let probe = try harness.database()
            if clears {
                // A clearing needn't wait either way.
                try await store.clean(keepsFor: nil, limit: .max)
                let all = try await store.clips(.all, kind: nil, matching: "", offset: 0, limit: 99).map(\.id)
                try await store.setPinned(true, all)
                try await harness.save("to be cleared")
            }
            let isRewriting = await harness.holdRewrite(after: clears ? 1 : 0)
            async let cleaning: Void =
                clears ? store.clear() : store.clean(keepsFor: nil, limit: .max)
            #expect(await waitUntil { isRewriting() })
            store.interruptCleaning()
            #expect(try await store.count(.all, kind: nil, matching: "") == count)
            try await cleaning
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
            #expect(try Data(contentsOf: URL(filePath: harness.file.path + "-wal")).isEmpty)
            // It needn't wait, and a call that came when nothing ran is forgotten.
            store.interruptCleaning()
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
            #expect(try await store.count(.all, kind: nil, matching: "") == count)
            try harness.expectSoundIndex()
        }
    }

    /// After each copy only what is old or too much goes.
    @Test func aCleaningAfterACopyDoesntRewrite() async throws {
        try await Harness.run { harness in
            let probe = try harness.database()
            try await harness.save("old")
            harness.wait(100)
            try await harness.save("new")
            try await harness.store.clean(keepsFor: 50, limit: .max, mayRewrite: false)
            #expect(try await harness.list() == ["new"])
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
            // Nor does it count as the one of this hour.
            try await harness.store.clean(keepsFor: 50, limit: .max, mayRewrite: true)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
        }
    }

    @Test func aRewriteOwedForADayIsNoticed() async throws {
        try await Harness.run { harness in
            let store = harness.store
            try await store.delete([try await harness.save("a").id])
            harness.setFreeSpace(StoreHarness.tooLittleToRewrite)
            try await store.clean(keepsFor: nil, limit: .max)
            harness.wait(80_000)
            // It counts from the first.
            try await store.delete([try await harness.save("b").id])
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(await !store.isRewriteLate)
            harness.wait(6_400)
            try await store.clean(keepsFor: nil, limit: .max, mayRewrite: false)
            #expect(await !store.isRewriteLate)
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(await store.isRewriteLate)
            harness.setFreeSpace()
            harness.wait(3_600)
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(await !store.isRewriteLate)
            // The next time starts anew.
            try await store.delete([try await harness.save("c").id])
            harness.setFreeSpace(StoreHarness.tooLittleToRewrite)
            harness.wait(3_600)
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(await !store.isRewriteLate)
        }
    }

    /// The store is busy with something else when it is asked to clean, and then told that there is no time for it.
    @MainActor @Test(arguments: [false, true]) func aRewriteThatWaitsDoesntBegin(clears: Bool) async throws {
        try await Harness.run { harness in
            let store = harness.store
            try await store.delete([try await harness.save("a").id])
            harness.hold()
            let busy = Task { try await harness.save("busy") }
            #expect(await waitUntil { harness.isHolding })
            var isAsked = false
            let cleaning = Task {
                // It is asked before anything else has its turn here, as both are on the main actor.
                isAsked = true
                if clears { try await store.clear() } else { try await store.clean(keepsFor: nil, limit: .max) }
            }
            #expect(await waitUntil { isAsked })
            store.interruptCleaning()
            harness.letGo()
            _ = try await busy.value
            try await cleaning.value
            let probe = try harness.database()
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
            // Only that one.
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
        }
    }

    /// Whatever runs when it is called, only a rewrite stops. How many of them do is up to how the threads take turns.
    @Test func onlyARewriteStops() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let thread = Thread { while !Thread.current.isCancelled { store.interruptCleaning() } }
            thread.start()
            defer { thread.cancel() }
            let probe = try harness.database()
            for number in 0..<150 {
                let clip = try await harness.save("text \(number) " + String(repeating: "word ", count: 500))
                try await store.rename(clip.id, to: "name \(number)")
                if number.isMultiple(of: 3) { try await store.delete([clip.id]) }
                // If one gets through, the next would wait for its hour and there would be nothing to stop.
                harness.wait(3_600)
                try await store.clean(keepsFor: nil, limit: .max)
            }
            // This one surely doesn't begin.
            try await store.delete([try await harness.save("last").id])
            harness.wait(3_600)
            let request = await store.interrupter.request()
            store.interruptCleaning()
            try await store.clean(keepsFor: nil, limit: .max, since: request)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
            thread.cancel()
            while !thread.isFinished { usleep(1_000) }
            // Nothing is left of the calls.
            harness.wait(3_600)
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
            #expect(try await store.count(.all, kind: nil, matching: "name") == 100)
            try harness.expectSoundIndex()
        }
    }

    /// With too little room SQLite would fill the volume, and then nothing could be saved or deleted.
    @Test func aRewriteNeedsRoom() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let count = try await fill(harness)
            let probe = try harness.database()
            func used() throws -> Int64 {
                func value(_ name: String) throws -> Int64 { try probe.scalarInteger("PRAGMA \(name)") ?? 0 }
                return try (value("page_count") - value("freelist_count")) * 4_096
            }
            let pieces = "SELECT COUNT(*) FROM search_data"
            let before = try probe.scalarInteger(pieces)
            // Enough for the file, but not for all else.
            harness.setFreeSpace(try used())
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
            #expect(try probe.scalarInteger(pieces) == before)
            harness.setFreeSpace()
            // It isn't time yet.
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)

            // Enough for the index, but not for the rest.
            harness.wait(3_600)
            harness.setFreeSpace(.max, try used())
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
            #expect(try Data(contentsOf: URL(filePath: harness.file.path + "-wal")).isEmpty)
            harness.wait(3_600)
            harness.setFreeSpace()
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
            #expect(try await store.count(.all, kind: nil, matching: "") == count)
            try harness.expectSoundIndex()
        }
    }

    /// The index still has all of what was cleared, but once it is made anew the rest needs little.
    @Test func clearingNeedsLittleRoom() async throws {
        try await Harness.run { harness in
            _ = try await fill(harness)
            let size = try FileManager.default.attributesOfItem(atPath: harness.file.path)[.size] as? Int64 ?? 0
            #expect(size > 10_000_000)
            try await harness.store.clear(mayRewrite: false)
            harness.setFreeSpace(size * 3 / 2 + 20_000_000, 21_000_000)
            try await harness.store.finishClearing()
            #expect(try harness.database().scalarInteger(ClipSchema.owesRewrite) == nil)
            let left = try FileManager.default.attributesOfItem(atPath: harness.file.path)[.size] as? Int64 ?? .max
            #expect(left < 1_000_000)
        }
    }

    /// A folder is on a volume that has some room, and the answer isn't an old one.
    @Test func theRealRoomIsKnown() throws {
        let free = try #require(ClipFiles.freeSpace(at: FileManager.default.temporaryDirectory))
        #expect(free > 0)
        #expect(ClipFiles.freeSpace(at: URL(filePath: "/nowhere/at/all")) == nil)
    }
}
