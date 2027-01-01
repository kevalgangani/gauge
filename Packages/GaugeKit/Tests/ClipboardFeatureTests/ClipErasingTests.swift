import Darwin
import Foundation
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// Lets this process write no file beyond `size` bytes, as on a full disk.
private func limitFiles(to size: rlim_t) {
    signal(SIGXFSZ, SIG_IGN)
    var limit = rlimit()
    getrlimit(RLIMIT_FSIZE, &limit)
    limit.rlim_cur = min(size, limit.rlim_max)
    #expect(setrlimit(RLIMIT_FSIZE, &limit) == 0)
}

/// Pins that what is deleted goes from the files too, and when.
@Suite struct ClipErasingTests {
    typealias Harness = StoreHarness

    /// `others` are deleted with it.
    @Test(arguments: [0, 100]) func deletedTextIsNowhereInTheFile(others: Int) async throws {
        try await Harness.run { harness in
            let store = harness.store
            try await harness.save("something else")
            let deleted = try await harness.save("qxzjvk")
            let edited = try await harness.save("wqyxgf")
            for number in 0..<50 { try await harness.save("filler \(number)") }
            try await store.rename(deleted.id, to: "jzqwvx")
            var ids = [deleted.id]
            for number in 0..<others { ids.append(try await harness.save("other \(number)").id) }
            #expect(try harness.isOnDisk("qxzjvk"))
            try await store.delete(ids)
            _ = try await store.replaceText(edited.id, with: "plain")
            try await store.clean(keepsFor: nil, limit: .max)
            for word in ["qxzjvk", "wqyxgf", "jzqwvx"] {
                for start in 0...3 {
                    let piece = String(word.dropFirst(start).prefix(3))
                    #expect(try !harness.isOnDisk(piece), "\(piece)")
                }
            }
            #expect(try await harness.list(matching: "filler").count == 50)
        }
    }

    /// The index once kept pieces of a longer text that was indexed more than once, whatever was done afterwards.
    @Test(arguments: [5_000, 9_000, 480_000], [false, true])
    func aTextIndexedManyTimesIsGoneToo(length: Int, clears: Bool) async throws {
        try await Harness.run { harness in
            let store = harness.store
            // Letters that nothing else here has. So few that each piece comes often: the list of its places is then
            // longer than a page of the index, which is what went wrong.
            let letters = "αβγδεζηθικλμ".prefix(length < 10_000 ? 2 : 12).map(String.init)
            func text() -> String { (0..<length / 2).map { _ in letters.randomElement() ?? "" }.joined() }
            let kept = try await harness.save("something to keep")
            try await store.setPinned(true, [kept.id])
            let clip = try await harness.save(text())
            for number in 0..<4 { try await store.rename(clip.id, to: "name \(number)") }
            _ = try await store.replaceText(clip.id, with: text())
            try await store.rename(clip.id, to: "last")
            try await store.delete([clip.id])
            if clears { try await store.clear() } else { try await store.clean(keepsFor: nil, limit: .max) }
            try harness.expectSoundIndex()
            for first in letters {
                for second in letters { #expect(try !harness.isOnDisk(first + second)) }
            }
            #expect(try await harness.list(matching: "keep") == ["something to keep"])
            #expect(try await harness.list(matching: "last").isEmpty)
        }
    }

    /// SQLite moves rows between pages as they come and go, and can leave a copy of one that is deleted later.
    @Test(arguments: [false, true]) func nothingIsLeftOfTextsOfAnyLength(clears: Bool) async throws {
        try await Harness.run { harness in
            var random = SystemRandomNumberGenerator()
            func word(_ number: Int) -> String { "w\(number)q" + UUID().uuidString }
            var texts: [(id: Int64, word: String)] = []
            for number in 0..<400 {
                let word = word(number)
                let filler = String(repeating: "filler ", count: [0, 5, 60, 500].randomElement(using: &random) ?? 0)
                texts.append((try await harness.save(word + " " + filler).id, word))
                if number.isMultiple(of: 3), let old = texts.randomElement(using: &random) {
                    try await harness.store.rename(old.id, to: "name of \(number)")
                }
            }
            let gone = clears ? texts : texts.filter { _ in Bool.random(using: &random) }
            if clears {
                try await harness.store.clear()
            } else {
                for text in gone { try await harness.store.delete([text.id]) }
                try await harness.store.clean(keepsFor: nil, limit: .max)
            }
            let bytes = try Data(contentsOf: harness.file) + Data(contentsOf: URL(filePath: harness.file.path + "-wal"))
            for text in gone { #expect(bytes.range(of: Data(text.word.utf8)) == nil) }
            #expect(try await harness.store.count(.all, kind: nil, matching: "") == texts.count - gone.count)
            try harness.expectSoundIndex()
        }
    }

    /// What is replaced is as private as what is deleted, and so is what the user typed.
    @Test func whatIsReplacedIsNotInTheLog() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let secret = try await harness.save("secret", isSecret: true)
            try await store.rename(secret.id, to: "OLDNAME")
            try await store.rename(secret.id, to: "other")
            #expect(try !harness.isOnDisk("OLDNAME"))

            var picture = Harness.picture()
            picture.isSecret = true
            let hidden = try await store.save(picture)
            try await store.setImageText("IMAGEWORDS", hidden.id)
            try await store.setImageText("IMAGEOTHER", hidden.id)
            #expect(try !harness.isOnDisk("IMAGEWORDS"))
            try await store.deleteImageTexts()
            #expect(try !harness.isOnDisk("IMAGEOTHER"))

            let collection = try await store.addCollection("FIRSTNAME", .red)
            try await store.renameCollection(collection.id, to: "SECONDNAME", .red)
            #expect(try !harness.isOnDisk("FIRSTNAME"))
            try await store.deleteCollection(collection.id)
            #expect(try !harness.isOnDisk("SECONDNAME"))
        }
    }

    /// Another program that reads the file keeps the log from being emptied.
    @Test func aLogThatWasInUseIsEmptiedLater() async throws {
        try await Harness.run { harness in
            let clip = try await harness.store.save(Harness.picture())
            try await harness.store.rename(clip.id, to: "PICTURENAME")
            let reader = try harness.database()
            try reader.execute("BEGIN")
            _ = try reader.scalarInteger("SELECT COUNT(*) FROM clips")
            try await harness.store.delete([clip.id])
            #expect(try harness.isOnDisk("PICTURENAME"))
            // A power loss could bring the item back, so its file is still there.
            try await harness.store.clean(keepsFor: nil, limit: .max)
            #expect(try harness.files("Blobs").count == 1)

            try reader.execute("COMMIT")
            try await harness.store.clean(keepsFor: nil, limit: .max)
            #expect(try !harness.isOnDisk("PICTURENAME"))
            #expect(try harness.files("Blobs").isEmpty)
        }
    }

    @Test func aCrashLosesNoErasing() async throws {
        try await Harness.run { harness in
            let clip = try await harness.save("CRASHWORD")
            let reader = try harness.database()
            try reader.execute("BEGIN")
            _ = try reader.scalarInteger("SELECT COUNT(*) FROM clips")
            try await harness.store.delete([clip.id])
            #expect(try harness.isOnDisk("CRASHWORD"))
            try reader.execute("COMMIT")
            // The first store is still open, as if it had never closed its file.
            let again = try await harness.reopened()
            #expect(try !harness.isOnDisk("CRASHWORD", in: ["-wal"]))
            #expect(try harness.database().scalarInteger(ClipSchema.owesRewrite) == 1)
            try await again.clean(keepsFor: nil, limit: .max)
            #expect(try harness.database().scalarInteger(ClipSchema.owesRewrite) == nil)
            #expect(try !harness.isOnDisk("CRASHWORD"))
        }
    }

    @Test func aRewriteThatFailsIsDoneLater() async throws {
        try await Harness.run { harness in
            let clip = try await harness.save("a")
            try await harness.save("b")
            try await harness.store.delete([clip.id])
            let writer = try harness.database()
            try writer.execute("BEGIN IMMEDIATE")
            try await harness.store.clean(keepsFor: nil, limit: .max)
            try writer.execute("ROLLBACK")
            #expect(try writer.scalarInteger(ClipSchema.owesRewrite) == 1)
            #expect(try await harness.list() == ["b"])
            harness.wait(3_600)
            try await harness.store.clean(keepsFor: nil, limit: .max)
            #expect(try writer.scalarInteger(ClipSchema.owesRewrite) == nil)
        }
    }

    /// What was written before it failed mustn't stay, and trying at each copy would write it again and again.
    /// It runs in a process of its own, as the limit is for all of a process.
    @Test func aRewriteWithoutRoomLeavesNothingAndWaits() async {
        await #expect(processExitsWith: .success) {
            try await Harness.run { harness in try await Self.rewriteWithoutRoom(harness) }
        }
    }

    private static func rewriteWithoutRoom(_ harness: Harness) async throws {
        let store = harness.store
        for _ in 0..<20 {
            let letters = (0..<100_000).map { _ in "abcdefghijklmnopqrstuvwxyz     ".randomElement() ?? " " }
            try await harness.save(String(letters))
        }
        try await store.delete([1])
        limitFiles(to: 1_000_000)
        for _ in 0..<3 {
            try await store.clean(keepsFor: nil, limit: .max)
            #expect(try Data(contentsOf: URL(filePath: harness.file.path + "-wal")).isEmpty)
        }
        limitFiles(to: .max)
        let probe = try harness.database()
        #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
        // There is room again, but it isn't time yet.
        try await store.clean(keepsFor: nil, limit: .max)
        #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
        harness.wait(3_600)
        try await store.clean(keepsFor: nil, limit: .max)
        #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
        #expect(try await store.count(.all, kind: nil, matching: "") == 19)
        try harness.expectSoundIndex()
    }

    /// Cleaning runs after each copy, and rewriting a long history takes a while.
    @Test func cleaningRewritesAboutOnceAnHour() async throws {
        try await Harness.run { harness in
            let probe = try harness.database()
            func deleteOne() async throws {
                try await harness.store.delete([try await harness.save("a").id])
                try await harness.store.clean(keepsFor: nil, limit: .max)
            }
            try await deleteOne()
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
            try await deleteOne()
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == 1)
            harness.wait(3_600)
            try await harness.store.clean(keepsFor: nil, limit: .max)
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
            try await deleteOne()
            try await harness.store.clear()
            #expect(try probe.scalarInteger(ClipSchema.owesRewrite) == nil)
        }
    }

    /// Only what was in the index is taken out of it: at each copy of something new there is nothing to erase. And
    /// only a rewrite writes all of it anew.
    @Test func savingSomethingNewErasesNothing() async throws {
        try await Harness.run { harness in
            try await harness.save("a word")
            try await harness.save("hidden", isSecret: true)
            #expect(try harness.database().scalarInteger(ClipSchema.owesRewrite) == nil)
            // Making it anew leaves one piece of the index, so several say that it wasn't done.
            let segments = "SELECT COUNT(DISTINCT segid) FROM search_idx"
            let clip = try await harness.save("other words")
            #expect(try harness.database().scalarInteger(segments) ?? 0 > 1)
            try await harness.store.rename(clip.id, to: "name")
            #expect(try harness.database().scalarInteger(segments) ?? 0 > 1)
            try await harness.store.delete([clip.id])
            #expect(try harness.database().scalarInteger(segments) ?? 0 > 1)
        }
    }
}
