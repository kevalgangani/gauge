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
        #expect(ClipStore.unsupportedFileName == "Clipboard.unsupported.sqlite")
        let tables = [
            "clips": """
            id digest position kind date isPinned collection isSecret staysShown hasStyles byteCount \
            characterCount width height sourceID sourceName isOtherDevice name excerpt imageText text
            """,
            "forms": "clip ordinal type data file",
            "collections": "id name color",
            "previews": "clip state title site imageFile iconFile tries byteCount",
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

    @Test func aNewerFileIsMovedAside() async throws {
        let blob = UUID().uuidString
        try await Harness.run { harness in
            try harness.database().execute("CREATE TABLE future(x); PRAGMA user_version = 99")
            let blobs = harness.directory.appending(path: "Blobs", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
            try Data([1]).write(to: blobs.appending(path: blob))
        } _: { harness in
            try await harness.save("a")
            try await harness.store.clean(keepsFor: nil, limit: .max)
            #expect(try await harness.list() == ["a"])
            let aside = try SQLiteDatabase(
                url: harness.directory.appending(path: ClipStore.unsupportedFileName))
            #expect(try aside.scalarInteger("PRAGMA user_version") == 99)
            // Its files are kept with it: without them the newer Gauge couldn't use it.
            #expect(try harness.files("Blobs.unsupported") == [blob])
            #expect(try harness.files("Blobs").isEmpty)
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
