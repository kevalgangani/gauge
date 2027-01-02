import Foundation
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// Pins what is saved for good, and how the store gets over a file it can't use and a write that fails.
@Suite struct ClipStoreRecoveryTests {
    typealias Harness = StoreHarness

    /// An update must read what an older Gauge wrote, so these never change without a new version.
    @Test func whatIsSavedKeepsItsNames() async throws {
        #expect(ClipKind.allCases.map(\.rawValue) == ["text", "link", "image", "files", "color"])
        #expect(
            LinkPreview.State.allCases.map(\.rawValue) == ["waiting", "ready", "noImage", "unreachable", "skipped"])
        #expect(
            CollectionColor.allCases.map(\.rawValue) == [
                "red", "orange", "yellow", "green", "mint", "blue", "purple", "pink",
            ])
        #expect(ClipStore.fileName == "Clipboard.sqlite")
        #expect(ClipStore.unsupportedFolderName == "Clipboard.unsupported")
        let tables = [
            "clips": """
            id digest position kind date isPinned collection isSecret staysShown hasStyles byteCount \
            characterCount width height sourceID sourceName isOtherDevice name excerpt imageText text \
            indexBytes
            """,
            "forms": "clip ordinal type data file",
            "collections": "id name color",
            "previews": "clip state title site imageFile iconFile tries byteCount",
            "meta": "key value",
            "search": "content",
        ]
        try await Harness.run { harness in
            let database = try harness.database()
            #expect(try database.scalarInteger("PRAGMA user_version") == 1)
            for (table, columns) in tables {
                let found = try database.scalarText("SELECT group_concat(name, ' ') FROM pragma_table_info('\(table)')")
                #expect(found == columns)
            }
        }
    }

    @Test func nothingWorksBeforeItIsOpen() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = ClipStore(directory: folder)
        await #expect(throws: ClipStoreError.notOpen) { try await store.save(Harness.copied("a")) }
        await #expect(throws: ClipStoreError.notOpen) { try await store.collections() }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func itIsAllThereAfterARestart() async throws {
        try await Harness.run { harness in
            let clip = try await harness.save("a", from: "Notes")
            let picture = try await harness.store.save(Harness.picture())
            let again = ClipStore(directory: harness.directory)
            try await again.open()
            try await again.open()
            #expect(try await again.clip(clip.id) == clip)
            #expect(try await again.content(picture.id) == Harness.picture())
            #expect(try await again.count(.all, kind: nil, matching: "notes") == 1)
        }
    }

    @Test func aDamagedFileIsReplaced() async throws {
        try await Harness.run { harness in
            try Data(repeating: 7, count: 10_000).write(to: harness.file)
        } _: { harness in
            #expect(try await harness.list().isEmpty)
            try await harness.save("a")
            #expect(try await harness.list() == ["a"])
        }
    }

    @Test func aFileWithOtherTablesIsReplaced() async throws {
        try await Harness.run { harness in
            try harness.database().execute("CREATE TABLE clips(x INTEGER)")
        } _: { harness in
            try await harness.save("a")
            #expect(try await harness.list(matching: "a") == ["a"])
        }
    }

    @Test func damageFoundLaterReplacesTheFile() async throws {
        try await Harness.run { harness in
            for number in 0..<200 { try await harness.save("text \(number)") }
            try harness.database().execute("PRAGMA wal_checkpoint(TRUNCATE)")
            let handle = try FileHandle(forWritingTo: harness.file)
            let size = try handle.seekToEnd()
            try handle.seek(toOffset: 4_096)
            try handle.write(contentsOf: Data(repeating: 7, count: Int(size) - 4_096))
            try handle.close()
            // A change by another connection, so the store reads its pages again.
            try? harness.database().execute("PRAGMA user_version = 1")
            await #expect(throws: ClipStoreError.self) {
                _ = try await harness.list(matching: "text")
                _ = try await harness.list()
            }
            try await harness.save("new")
            #expect(try await harness.list() == ["new"])
        }
    }

    /// 300 items, the last 3 pinned.
    private func fill(_ harness: Harness) async throws {
        for number in 0..<300 { try await harness.save("text \(number)", isSecret: number == 0) }
        try await harness.store.setPinned(true, [298, 299, 300])
        // The number of a deleted item isn't given out again after a repair either.
        try await harness.store.delete([try await harness.save("deleted").id])
    }

    private func expectAll(in store: ClipStore) async throws {
        #expect(try await store.count(.all, kind: nil, matching: "") == 300)
        #expect(try await store.count(.pinned, kind: nil, matching: "") == 3)
        // All but the hidden one.
        #expect(try await store.count(.all, kind: nil, matching: "text") == 299)
        #expect(try await store.content(7) == Harness.copied("text 6"))
        #expect(try await store.save(Harness.copied("new")).id == 302)
    }

    @Test(arguments: ["search_data", "search_idx", "search_content", "search_config", "search"])
    func aDamagedIndexIsMadeAnewAtOpening(_ table: String) async throws {
        try await Harness.run { harness in
            try await fill(harness)
            try harness.damage(table)
            try await expectAll(in: try await harness.reopened())
            #expect(try harness.database().scalarText("PRAGMA quick_check") == "ok")
        }
    }

    /// The highest number of an item can be lower than one that was given out, so the next ones start far above.
    @Test func damagedNumbersAreNotGivenOutAgain() async throws {
        try await Harness.run { harness in
            var ids: [Int64] = []
            for text in ["a", "b", "c", "d", "e"] { ids.append(try await harness.save(text).id) }
            try await harness.store.delete([ids[4]])
            _ = try await harness.store.addCollection("Work", .blue)
            let last = try await harness.store.addCollection("Home", .red)
            try await harness.store.deleteCollection(last.id)
            try harness.damage("sqlite_sequence")
            let again = try await harness.reopened()
            #expect(try await again.count(.all, kind: nil, matching: "") == 4)
            #expect(try await again.save(Harness.copied("f")).id == ids[3] + 1_000_001)
            #expect(try await again.addCollection("Other", .red).id == 1_000_002)
        }
    }

    @Test func damagedNumbersOfNothingAreNotGivenOutAgain() async throws {
        try await Harness.run { harness in
            try await harness.store.delete([try await harness.save("a").id])
            try harness.damage("sqlite_sequence")
            let again = try await harness.reopened()
            #expect(try await again.save(Harness.copied("b")).id == 1_000_001)
            #expect(try await again.addCollection("Work", .red).id == 1_000_001)
        }
    }

    /// `isGone`: the file of an item is deleted, otherwise it can't be read.
    @Test(arguments: [true, false]) func anItemWithoutItsFileStopsNothing(isGone: Bool) async throws {
        try await Harness.run { harness in
            let text = "start " + String(repeating: "long ", count: 20_000)
            let clip = try await harness.save(text)
            try await harness.save("other")
            let blob = harness.directory.appending(path: "Blobs/\(try harness.files("Blobs")[0])")
            if isGone {
                try FileManager.default.removeItem(at: blob)
            } else {
                try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: blob.path)
            }
            try await harness.store.rename(clip.id, to: "First")
            #expect(try await harness.list(matching: "first").count == 1)
            try harness.damage("search")
            let again = try await harness.reopened()
            #expect(try await again.count(.all, kind: nil, matching: "") == 2)
            for query in ["first", "start"] {
                #expect(try await again.count(.all, kind: nil, matching: query) == 1)
            }
            if isGone { #expect(try await again.content(clip.id) == nil) }
        }
    }

    /// The old file is replaced only once all of its log is in it: after a crash in between it must be whole.
    @Test func aRepairWaitsForTheLog() async throws {
        try await Harness.run { harness in
            try await fill(harness)
            let reader = try harness.database()
            try reader.execute("BEGIN")
            _ = try reader.scalarInteger("SELECT COUNT(*) FROM clips")
            try await harness.save("in the log")
            try harness.damage("search", emptiesLog: false)
            await #expect(throws: ClipStoreError.self) { try await harness.reopened() }
            try reader.execute("COMMIT")
            let again = try await harness.reopened()
            #expect(try await again.count(.all, kind: nil, matching: "log") == 1)
            #expect(try await again.count(.all, kind: nil, matching: "") == 301)
        }
    }

    @Test func aDamagedIndexIsMadeAnewInUse() async throws {
        try await Harness.run { harness in
            try await fill(harness)
            try harness.damage("search")
            // A change by another connection, so the store reads its pages again.
            try harness.database().execute("PRAGMA user_version = 1")
            // The call that finds it does what it is asked.
            try await harness.save("found")
            #expect(try await harness.list(matching: "found") == ["found"])
            #expect(try await harness.store.count(.pinned, kind: nil, matching: "text") == 3)
            #expect(try await harness.store.count(.all, kind: nil, matching: "") == 301)
        }
    }

    @Test(arguments: ["", "-wal", "-shm"]) func aLinkInPlaceOfAFileIsntFollowed(_ suffix: String) async throws {
        try await Harness.run { harness in
            let outside = harness.parent.appending(path: "outside")
            try SQLiteDatabase(url: outside).execute("CREATE TABLE mine(x); INSERT INTO mine VALUES (1)")
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: outside.path)
            try Data(contentsOf: outside).write(to: harness.parent.appending(path: "copy"))
            let link = URL(filePath: harness.file.path + suffix)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        } _: { harness in
            try await harness.save("a")
            #expect(try await harness.list() == ["a"])
            let outside = harness.parent.appending(path: "outside")
            #expect(try Data(contentsOf: outside) == Data(contentsOf: harness.parent.appending(path: "copy")))
            let mode = try FileManager.default.attributesOfItem(atPath: outside.path)[.posixPermissions] as? Int
            #expect(mode == 0o644)
        }
    }

    @Test func aWriteThatFailsMidwayChangesNothing() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let old = Harness.copied("old", styles: String(repeating: "x", count: 70_000))
            let clip = try await store.save(old)
            let blobs = try harness.files("Blobs")
            let refuse = "BEGIN SELECT RAISE(ABORT, 'words that were copied'); END"
            try harness.database().execute("CREATE TRIGGER refuse BEFORE INSERT ON forms \(refuse)")
            // 19 is SQLITE_CONSTRAINT. The error has the code and nothing else.
            let refused = ClipStoreError.database(code: 19)
            await #expect(throws: refused) { try await store.save(Harness.picture()) }
            await #expect(throws: refused) { try await store.save(old) }
            await #expect(throws: refused) { try await store.replaceText(clip.id, with: "new") }
            #expect(try await harness.list() == ["old"])
            #expect(try await harness.list(matching: "old") == ["old"])
            #expect(try await store.clip(clip.id) == clip)
            #expect(try await store.content(clip.id) == old)
            #expect(try harness.files("Blobs") == blobs)
            try harness.database().execute("DROP TRIGGER refuse")
            #expect(try await store.replaceText(clip.id, with: "new").excerpt == "new")
        }
    }

    @Test func aFileThatCantBeWrittenSavesNothing() async throws {
        try await Harness.run { harness in
            let blobs = harness.directory.appending(path: "Blobs").path
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: blobs)
            await #expect(throws: ClipStoreError.file(code: CocoaError.fileWriteNoPermission.rawValue)) {
                try await harness.store.save(Harness.picture())
            }
            #expect(try await harness.list().isEmpty)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: blobs)
            _ = try await harness.store.save(Harness.picture())
            #expect(try await harness.list().count == 1)
        }
    }

    @Test func anItemWithoutItsFileHasNoContent() async throws {
        try await Harness.run { harness in
            let clip = try await harness.store.save(Harness.picture())
            for file in try harness.files("Blobs") {
                try FileManager.default.removeItem(at: harness.directory.appending(path: "Blobs/\(file)"))
            }
            #expect(try await harness.store.content(clip.id) == nil)
            try await harness.store.delete([clip.id])
            #expect(try await harness.list().isEmpty)
        }
    }
}
