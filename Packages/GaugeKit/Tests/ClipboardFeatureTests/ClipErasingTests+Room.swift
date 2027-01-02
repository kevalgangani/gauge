import Foundation
import SQLiteKit
import Testing
import os

@testable import ClipboardFeature

/// Deleting much needs room for SQLite's log of changes. Without that it isn't begun: SQLite can't even empty the log
/// of a volume it has filled, and the history can't be opened then.
extension ClipErasingTests {
    private static let noRoom = ClipStoreError.database(code: 13)
    /// Too little for what is large, and enough for what isn't.
    private static let little: Int64 = 4_000_000

    /// What deletes more than what the user names.
    enum Deletion: CaseIterable {
        case chosen, old, tooMuch

        func run(_ store: ClipStore, _ ids: [Int64]) async throws {
            switch self {
            case .chosen: try await store.delete(ids)
            case .old: try await store.clean(keepsFor: 0, limit: .max, mayRewrite: false)
            case .tooMuch: try await store.clean(keepsFor: nil, limit: 0, mayRewrite: false)
            }
        }
    }

    /// Saves `count` items of 60,000 letters, which aren't in the index.
    private func fill(_ harness: Harness, _ count: Int) async throws -> [Int64] {
        var ids: [Int64] = []
        for number in 0..<count {
            let text = "\(number) " + String(repeating: "secret project ", count: 4_000)
            ids.append(try await harness.save(text, isSecret: true).id)
        }
        harness.wait(1)
        return ids
    }

    private func count(_ harness: Harness) async throws -> Int {
        try await harness.store.count(.all, kind: nil, matching: "")
    }

    private func log(_ harness: Harness) throws -> Data {
        try Data(contentsOf: URL(filePath: harness.file.path + "-wal"))
    }

    @Test(arguments: Deletion.allCases) func deletingMuchNeedsRoom(deletion: Deletion) async throws {
        try await Harness.run { harness in
            let ids = try await fill(harness, 50)
            harness.setFreeSpace(Self.little)
            await #expect(throws: Self.noRoom) { try await deletion.run(harness.store, ids) }
            #expect(try await count(harness) == 50)
            #expect(try log(harness).isEmpty)
            harness.setFreeSpace()
            try await deletion.run(harness.store, ids)
            #expect(try await count(harness) == 0)
        }
    }

    /// The room can go on the way: each part asks again, and what is deleted until then stays so.
    @Test func eachPartOfAClearingNeedsRoom() async throws {
        try await Harness.run { harness in
            _ = try await fill(harness, 100)
            harness.setFreeSpace(.max, Self.little)
            await #expect(throws: Self.noRoom) { try await harness.store.clear() }
            let left = try await count(harness)
            #expect(left > 0 && left < 100)
            #expect(try log(harness).isEmpty)
            harness.setFreeSpace()
            try await harness.store.clear()
            #expect(try await count(harness) == 0)
        }
    }

    /// The parts of a long history are small when its items are, but there are many.
    @Test func clearingManySmallItemsNeedsRoom() async throws {
        try await Harness.run { harness in
            for number in 0..<250 { try await harness.save("text \(number)") }
            harness.setFreeSpace(Self.little)
            await #expect(throws: Self.noRoom) { try await harness.store.clear() }
            #expect(try await count(harness) == 250)
        }
    }

    /// Cleaning what takes much more than what is free, a part at a time.
    @Test func cleaningNeedsNoMoreRoomThanAPartOfIt() async throws {
        try await Harness.run { harness in
            _ = try await fill(harness, 200)
            harness.setFreeSpace(36_000_000)
            try await harness.store.clean(keepsFor: 0, limit: .max, mayRewrite: false)
            #expect(try await count(harness) == 0)
        }
    }

    /// What the user deletes takes hardly any room, and a full disk is when it is wanted.
    @Test(arguments: Deletion.allCases + [nil]) func deletingLittleNeedsLittleRoom(deletion: Deletion?) async throws {
        try await Harness.run { harness in
            for number in 0..<20 { try await harness.save("text \(number)") }
            harness.wait(1)
            harness.setFreeSpace(1_500_000)
            if let deletion {
                try await deletion.run(harness.store, Array(1...20))
            } else {
                try await harness.store.clear()
            }
            #expect(try await count(harness) == 0)
            _ = try await harness.save("one")
            harness.setFreeSpace(300_000)
            try await harness.store.delete([21])
            #expect(try await count(harness) == 0)
        }
    }

    /// Pictures are files, which go with them: what is cleared makes more room than it takes on the way.
    @Test(arguments: Deletion.allCases + [nil]) func manyPicturesNeedNoRoomToSpare(deletion: Deletion?) async throws {
        try await Harness.run { harness in
            var ids: [Int64] = []
            for byte in UInt8(0)..<220 { ids.append(try await harness.store.save(Harness.picture(byte)).id) }
            harness.wait(1)
            harness.setFreeSpace(1_500_000)
            if let deletion {
                try await deletion.run(harness.store, ids)
            } else {
                try await harness.store.clear()
            }
            #expect(try await count(harness) == 0)
            #expect(try harness.files("Blobs").isEmpty)
        }
    }

    /// One picture doesn't make up for the log of many texts.
    @Test func aFewPicturesDoNotMakeRoomForMuchText() async throws {
        try await Harness.run { harness in
            _ = try await harness.store.save(Harness.picture())
            _ = try await fill(harness, 50)
            harness.setFreeSpace(Self.little)
            await #expect(throws: Self.noRoom) { try await harness.store.clear() }
            #expect(try await count(harness) == 51)
        }
    }

    /// It can't be split, and its part of the index is reckoned at five times its length.
    @Test(arguments: Deletion.allCases + [nil]) func aLongTextNeedsOnlyWhatItTakes(deletion: Deletion?) async throws {
        try await Harness.run { harness in
            var ids = [try await harness.save("short").id]
            ids.append(try await harness.save(Self.words(600_000)).id)
            harness.wait(1)
            let needed = try await harness.store.room(toDelete: [ids[1]])
            #expect(needed < 9_000_000)
            func run() async throws {
                // All that the user names goes at once.
                if let deletion {
                    try await deletion.run(harness.store, deletion == .chosen ? [ids[1]] : ids)
                } else {
                    try await harness.store.clear()
                }
            }
            harness.setFreeSpace(needed - 1)
            await #expect(throws: Self.noRoom) { try await run() }
            #expect(try await harness.store.clip(ids[1]) != nil)
            harness.setFreeSpace(needed)
            try await run()
            #expect(try await harness.store.clip(ids[1]) == nil)
        }
    }

    /// When the room goes on the way, what is left is the newest.
    @Test(arguments: [Deletion.old, .tooMuch]) func theOldestGoFirst(deletion: Deletion) async throws {
        try await Harness.run { harness in
            let ids = try await fill(harness, 100)
            // Where an item is in the list counts, not when it was first copied.
            try await harness.store.touch([ids[0]])
            harness.wait(1)
            harness.setFreeSpace(.max, Self.little)
            await #expect(throws: Self.noRoom) { try await deletion.run(harness.store, ids) }
            let left = try await harness.store.clips(.all, kind: nil, matching: "", offset: 0, limit: 200).map(\.id)
            #expect(left.count < 100)
            #expect(left == Array(([ids[0]] + ids.dropFirst().reversed()).prefix(left.count)))
        }
    }

    /// The same disk for real: what a small deletion asks for is enough, in a history with much in it.
    @Test(arguments: [(1, 10), (1, 60_000), (5, 1_000), (20, 100), (150, 100), (30, 9_000), (1, 600_000)])
    func aDeletionTakesNoMoreRoomThanItAsksFor(count: Int, length: Int) async throws {
        try await Harness.run { harness in
            for _ in 0..<600 { try await harness.save(Self.words(300)) }
            for _ in 0..<count { try await harness.save(Self.words(length)) }
            let probe = try harness.database()
            _ = try ClipSchema.emptyLog(of: probe)
            let ids = Array(Int64(601)...Int64(600 + count))
            let needed = try await harness.store.room(toDelete: ids)
            // Whoever reads keeps the log from being emptied.
            try probe.execute("BEGIN")
            _ = try probe.scalarInteger("SELECT COUNT(*) FROM clips")
            try await harness.store.delete(ids)
            #expect(try log(harness).count < needed)
            try probe.execute("COMMIT")
        }
    }

    /// What is in other parts of the history each touches pages of its own, and SQLite puts parts of the index
    /// together now and then. `text`: how long the text found in each picture is.
    @Test(arguments: [(20, 3_000, 0), (150, 3_000, 0), (200, 3_000, 0), (200, 3_000, 1_000), (1_000, 2_000, 0)])
    func neitherDoScatteredPictures(count: Int, others: Int, text: Int) async throws {
        try await Harness.run { harness in
            var ids: [Int64] = []
            for number in 0..<others {
                harness.wait(1)
                try await harness.save(Self.words(300))
                guard number * count / others >= ids.count else { continue }
                let id = try await harness.store.save(Harness.picture(number: number)).id
                if text > 0 { try await harness.store.setImageText(Self.words(text), id) }
                ids.append(id)
            }
            let probe = try harness.database()
            // As if each had a file, which makes more room than all that the log takes.
            try probe.execute("UPDATE clips SET byteCount = 1000000 WHERE kind = 'image'")
            _ = try ClipSchema.emptyLog(of: probe)
            let needed = try await harness.store.room(toDelete: ids)
            #expect(needed < 30_000_000)
            try probe.execute("BEGIN")
            _ = try probe.scalarInteger("SELECT COUNT(*) FROM clips")
            try await harness.store.delete(ids)
            #expect(try log(harness).count < needed)
            try probe.execute("COMMIT")
        }
    }

    /// SQLite can put parts of the index together at any deletion: 4.6 MB were measured for a single item. That can't
    /// take more than all there is, so a short history needs no more for it.
    @Test func aDeletionHasRoomForTheIndex() async throws {
        try await Harness.run { harness in
            let first = try await harness.save("one").id
            #expect(try await harness.store.room(toDelete: [first]) < 1_000_000)
            for _ in 0..<2_000 { try await harness.save(Self.words(600)) }
            #expect(try await harness.store.room(toDelete: [first]) > 5_000_000)
        }
    }

    /// Clearing is what makes room, so a history of hundreds of megabytes can be cleared with much less.
    @Test func aLongHistoryIsClearedWithLittleRoom() async throws {
        try await Harness.run { harness in
            let pinned = try await harness.save("pinned").id
            try await harness.store.setPinned(true, [pinned])
            try harness.database().execute("UPDATE forms SET data = zeroblob(200000000) WHERE clip = \(pinned)")
            for number in 0..<250 { try await harness.save("text \(number)") }
            let ids = Array(pinned + 1...pinned + 200)
            #expect(try await harness.store.room(toDelete: ids) < 45_000_000)
            // Without room to spare there is more for the index: 21 MB were measured besides the items' own.
            try harness.database().execute("UPDATE clips SET byteCount = 1000000")
            #expect(try await harness.store.room(toDelete: ids) > 30_000_000)
            harness.setFreeSpace(45_000_000)
            try await harness.store.clear(mayRewrite: false)
            #expect(try await count(harness) == 1)
        }
    }

    private static func words(_ length: Int) -> String {
        String((0..<length).map { _ in "abcdefghijklmnopqrstuvwxyz     ".randomElement() ?? " " })
    }

    // MARK: Busy

    /// Another connection writes, and is done a little later. Nothing is given up for that.
    @Test func aLateClearingWaitsWhileTheHistoryIsBusy() async throws {
        try await Harness.run { harness in
            try await harness.save("cleared")
            try harness.noteClearing()
            let probe = try harness.database()
            try probe.execute("BEGIN IMMEDIATE")
            let again = harness.another()
            let told = OSAllocatedUnfairLock(initialState: 0)
            let hook = await again.onLateClearing
            hook.withLock { $0.run = { _ in told.withLock { $0 += 1 } } }
            try await again.open()
            await #expect(throws: ClipStoreError.database(code: 5)) { try await again.save(Harness.copied("new")) }
            #expect(told.withLock { $0 } == 0)
            #expect(harness.files.clearing != nil)
            try probe.execute("COMMIT")
            _ = try await again.save(Harness.copied("new"))
            #expect(try await harness.list() == ["new"])
            #expect(harness.files.clearing == nil)
        }
    }

    // MARK: With the previews of links

    private static let preview = LinkPreview(state: .noImage, title: "A", site: "a.com", tries: 1)

    /// Each part of a clearing is a change of the list, also when only previews change besides.
    @Test(arguments: [false, true]) func aClearingIsSaidToBeARealChange(fails: Bool) async throws {
        try await Harness.run { harness in
            _ = try await fill(harness, 100)
            let link = try await harness.save("https://a.com/1").id
            try await harness.store.setPinned(true, [link])
            try await harness.store.setPreview(Self.preview, image: nil, icon: nil, link)
            var changes = harness.store.changes().makeAsyncIterator()
            if fails { harness.setFreeSpace(.max, Self.little) }
            _ = try? await harness.store.clear(mayRewrite: false)
            try await harness.store.deletePreviews()
            #expect(try await harness.list().count < 100)
            #expect(await changes.next() == .any)
            try await harness.store.setPreview(Self.preview, image: nil, icon: nil, link)
            #expect(await changes.next() == .previews([link]))
        }
    }

    /// The user turns previews off while a clearing from before the start is still to be done. That comes first, or is
    /// given up. Either way the previews go.
    @Test(arguments: [false, true]) func deletingPreviewsWaitsForALateClearingAndNotForGood(fails: Bool) async throws {
        try await Harness.run { harness in
            let link = try await harness.save("https://a.com/1").id
            try await harness.store.setPinned(true, [link])
            try await harness.store.setPreview(Self.preview, image: nil, icon: nil, link)
            try await harness.save("cleared")
            try harness.noteClearing()
            let probe = try harness.database()
            try probe.execute("CREATE TRIGGER stop BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, ''); END")
            let again = try await harness.reopened()
            if !fails { try probe.execute("DROP TRIGGER stop") }
            try await again.deletePreviews()
            #expect(try await again.clip(link)?.preview == nil)
            #expect(try await harness.list() == (fails ? ["cleared"] : []) + ["https://a.com/1"])
            #expect(harness.files.clearing == nil)
        }
    }
}

extension StoreHarness {
    /// A picture so small that it has no file.
    fileprivate static func picture(number: Int) -> Copied {
        let form = ClipForm(type: "public.png", data: Data(String(number).utf8))
        return Copied(kind: .image, text: "", forms: [form], source: ClipSource())
    }
}

extension ClipStore {
    fileprivate func room(toDelete ids: [Int64]) throws -> Int64 { try reading { try room(toDelete: ids, in: $0) } }
}
