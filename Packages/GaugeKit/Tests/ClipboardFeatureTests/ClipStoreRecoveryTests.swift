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

    // MARK: A newer history

    private static let blob = UUID().uuidString

    private func makeNewer(_ harness: Harness) throws {
        try harness.database().execute("CREATE TABLE future(x); PRAGMA user_version = 99")
        let blobs = harness.directory.appending(path: "Blobs", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        try Data([1]).write(to: blobs.appending(path: Self.blob))
    }

    /// It is laid out as it was, so a newer Gauge can use it again.
    private func expectAside(_ harness: Harness) async throws {
        try await harness.save("a")
        try await harness.store.clean(keepsFor: nil, limit: .max)
        #expect(try await harness.list() == ["a"])
        let folder = ClipStore.unsupportedFolderName
        let aside = try SQLiteDatabase(url: harness.directory.appending(path: "\(folder)/\(ClipStore.fileName)"))
        #expect(try aside.scalarInteger("PRAGMA user_version") == 99)
        #expect(try harness.files("\(folder)/Blobs") == [Self.blob])
        #expect(try harness.files("Blobs").isEmpty)
        #expect(try !harness.files("").contains("Clipboard.moving"))
    }

    @Test func aNewerFileIsMovedAside() async throws {
        try await Harness.run(prepare: makeNewer, expectAside)
    }

    /// `moved`: how far the move was when Gauge ended.
    @Test(arguments: [[], ["Clipboard.sqlite"], ["Clipboard.sqlite", "Blobs"]])
    func aMoveThatWasCutShortIsEnded(_ moved: [String]) async throws {
        try await Harness.run(
            prepare: { harness in
                try makeNewer(harness)
                let moving = harness.directory.appending(path: "Clipboard.moving", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: moving, withIntermediateDirectories: true)
                for name in moved {
                    try FileManager.default.moveItem(
                        at: harness.directory.appending(path: name), to: moving.appending(path: name))
                }
            }, expectAside)
    }

    @Test func clearingDeletesTheNewerOneToo() async throws {
        try await Harness.run(prepare: makeNewer) { harness in
            let beside = harness.directory.appending(path: "beside")
            try Data([1]).write(to: beside)
            try await harness.store.clear()
            let names = try harness.files("").filter { !$0.hasPrefix(ClipStore.fileName) }
            #expect(names == ["Blobs", "Previews", "beside"])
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
