import Foundation
import SQLiteKit
import Testing

@testable import ClipboardFeature

/// A clearing that comes late, because Gauge ended before the deletion, deletes only what was there when the user
/// asked, and one that the user was told had failed deletes nothing.
extension ClipErasingTests {
    /// What the user does before the clearing could be carried out.
    enum Change: CaseIterable {
        case copiesAgain, unpins, takesOut, copiesNew

        func make(_ store: ClipStore, pinned: Int64, collected: Int64) async throws {
            switch self {
            case .copiesAgain: _ = try await store.save(Harness.copied("cleared"))
            case .unpins: try await store.setPinned(false, [pinned])
            case .takesOut: try await store.move([collected], toCollection: nil)
            case .copiesNew: _ = try await store.save(Harness.copied("new"))
            }
        }

        var left: [String] {
            switch self {
            case .copiesAgain: ["cleared", "collected", "pinned"]
            case .unpins, .takesOut: ["collected", "pinned"]
            case .copiesNew: ["new", "collected", "pinned"]
            }
        }
    }

    /// Has nothing be deleted until ``allowDeleting(_:)``.
    private func forbidDeleting(_ harness: Harness) throws {
        try harness.database().execute(
            "CREATE TRIGGER stop BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, ''); END")
    }

    private func allowDeleting(_ harness: Harness) throws { try harness.database().execute("DROP TRIGGER stop") }

    /// The deletion is tried at the start and fails. Then nothing changes before it is done.
    @Test(arguments: Change.allCases) func nothingChangesBeforeALateClearing(change: Change) async throws {
        try await Harness.run { harness in
            let pinned = try await harness.save("pinned").id
            try await harness.store.setPinned(true, [pinned])
            let collected = try await harness.save("collected").id
            _ = try await harness.store.addCollection("C", .blue, with: [collected])
            try await harness.save("cleared")
            try harness.noteClearing()
            try forbidDeleting(harness)
            let again = try await harness.reopened()
            for _ in 0..<2 {
                await #expect(throws: ClipStoreError.self) {
                    try await change.make(again, pinned: pinned, collected: collected)
                }
            }
            #expect(try await harness.list() == ["cleared", "collected", "pinned"])
            #expect(harness.files.hasClearing)
            try allowDeleting(harness)
            harness.wait(1)
            try await change.make(again, pinned: pinned, collected: collected)
            #expect(try await harness.list() == change.left)
            try await again.finishClearing()
            _ = try await harness.reopened()
            #expect(try await harness.list() == change.left)
            #expect(!harness.files.hasClearing)
        }
    }

    /// As it can't be taken away, it is there at each start.
    @Test func aNoteThatStaysClearsOnce() async throws {
        try await Harness.run { harness in
            let pinned = try await harness.save("pinned").id
            try await harness.store.setPinned(true, [pinned])
            try await harness.save("cleared")
            try harness.noteClearing()
            try harness.keepNote(true)
            defer { try? harness.keepNote(false) }
            var again = try await harness.reopened()
            #expect(try await harness.list() == ["pinned"])
            try await again.finishClearing()
            try await again.setPinned(false, [pinned])
            again = try await harness.reopened()
            #expect(try await harness.list() == ["pinned"])
            // Nor after one that couldn't write a note of its own.
            try await again.setPinned(true, [pinned])
            try await again.clear()
            try await again.setPinned(false, [pinned])
            again = try await harness.reopened()
            #expect(try await harness.list() == ["pinned"])
            #expect(harness.files.hasClearing)
        }
    }

    /// Someone put another history in its place.
    @Test func theNoteOfAnotherHistoryDeletesNothing() async throws {
        try await Harness.run { first in
            try await first.save("a")
            try first.noteClearing()
            let note = try Data(contentsOf: first.files.note)
            try await Harness.run { harness in
                try await harness.save("b")
                try note.write(to: harness.files.note)
                let again = try await harness.reopened()
                #expect(try await harness.list() == ["b"])
                #expect(!harness.files.hasClearing)
                try await again.clear()
                #expect(try await harness.list().isEmpty)
            }
        }
    }

    /// The user is told that nothing was cleared, and that holds after a restart.
    @Test func aFailedClearingWhoseNoteCantBeEmptiedLeavesNone() async throws {
        try await Harness.run { harness in
            try await failToClear(harness) {
                // Files can go, but none can come.
                try? FileManager.default.runChmod("+a", "everyone deny add_file", harness.directory)
            }
            try FileManager.default.runChmod("-N", nil, harness.directory)
            #expect(!harness.files.hasClearing)
            _ = try await harness.reopened()
            #expect(try await harness.list() == ["b"])
        }
    }

    /// The same when the note can't be removed either.
    @Test func aFailedClearingIsntDoneWhileGaugeRuns() async throws {
        try await Harness.run { harness in
            try await failToClear(harness) { harness.setFolderMode(0o500) }
            harness.setFolderMode(0o700)
            #expect(harness.files.hasClearing)
            await harness.store.close()
            #expect(try await harness.store.clip(2)?.excerpt == "b")
            try await harness.store.finishClearing()
            #expect(try await harness.list() == ["b"])
            // Once something could be saved, that holds after a restart too.
            try await harness.save("c")
            _ = try await harness.reopened()
            #expect(try await harness.list() == ["c", "b"])
            // And the next one works.
            try await harness.store.clear()
            #expect(try await harness.list().isEmpty)
        }
    }

    /// Its number is higher, and mustn't be forgotten for that of the one that failed.
    @Test func aClearingRightAfterAFailedOneIsDoneOnce() async throws {
        try await Harness.run { harness in
            try await failToClear(harness) {}
            try await harness.store.clear()
            #expect(try await harness.list().isEmpty)
            #expect(try harness.database().scalarInteger(ClipSchema.lastClearing) == 3)
        }
    }

    /// Has a clearing wait for its rewrite, then another of "b" fail, with `body` in the middle of that.
    private func failToClear(_ harness: Harness, _ body: @escaping @Sendable () -> Void) async throws {
        try await harness.save("a")
        let request = await harness.store.interrupter.request()
        harness.store.interruptCleaning()
        try await harness.store.clear(since: request)
        try await harness.save("b")
        let database = try harness.database()
        // That comes after the time was asked for.
        try database.execute(
            """
            CREATE TRIGGER stop BEFORE INSERT ON meta WHEN NEW.key = 'owesClearing'
            BEGIN SELECT RAISE(ABORT, ''); END
            """)
        harness.whenAskedForTime(body)
        await #expect(throws: ClipStoreError.self) { try await harness.store.clear() }
        harness.whenAskedForTime {}
        try database.execute("DROP TRIGGER stop")
    }

    /// Anything else may be there by mistake, and deletes the history.
    @Test(arguments: [
        "", "99", "9 9", "abc 99 def 5", "9 9 9", "1 9 9 9", "Gauge clearing 1 9 9", "Gauge clearing 2 9 9 9",
        "Gauge clearing 1 9 9 9\n", " Gauge clearing 1 9 9 9", "Gauge clearing 1 9 9  9", "Gauge clearing 1 9 9 9 9",
        "Gauge clearing 1 +9 9 9", "Gauge clearing 1 9 09 9", "gauge clearing 1 9 9 9", "Gauge clearing 1 9 9 x",
    ])
    func onlyTheExactFormIsANote(text: String) async throws {
        try await Harness.run { harness in
            try await harness.save("a")
            try Data(text.utf8).write(to: harness.files.note)
            #expect(harness.files.clearing == nil)
            _ = try await harness.reopened()
            #expect(try await harness.list() == ["a"])
            #expect(!harness.files.hasClearing)
        }
    }
}

extension FileManager {
    /// Changes who may do what in `folder`, in ways that Foundation can't.
    fileprivate func runChmod(_ option: String, _ rule: String?, _ folder: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/chmod")
        process.arguments = [option] + (rule.map { [$0] } ?? []) + [folder.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
}
