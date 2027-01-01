import Foundation
import SQLiteKit
import Testing
import os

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

    /// A store that was opened with such a note, and what the changes are for.
    private struct Late {
        let store: ClipStore
        let pinned: Int64
        let collected: Int64
    }

    /// Has "pinned", "collected" and "cleared", and a note as if Gauge had ended before the deletion. That is tried at
    /// the start of another store, and fails.
    private func startLate(_ harness: Harness) async throws -> Late {
        let pinned = try await harness.save("pinned").id
        try await harness.store.setPinned(true, [pinned])
        let collected = try await harness.save("collected").id
        _ = try await harness.store.addCollection("C", .blue, with: [collected])
        try await harness.save("cleared")
        try harness.noteClearing()
        try forbidDeleting(harness)
        let again = try await harness.reopened()
        #expect(try await harness.list() == ["cleared", "collected", "pinned"])
        #expect(harness.files.hasClearing)
        harness.wait(1)
        return Late(store: again, pinned: pinned, collected: collected)
    }

    @Test(arguments: Change.allCases) func aLateClearingComesBeforeAnyChange(change: Change) async throws {
        try await Harness.run { harness in
            let late = try await startLate(harness)
            let (again, pinned) = (late.store, late.pinned)
            try allowDeleting(harness)
            try await change.make(again, pinned: pinned, collected: late.collected)
            #expect(try await harness.list() == change.left)
            try await again.finishClearing()
            _ = try await harness.reopened()
            #expect(try await harness.list() == change.left)
            #expect(!harness.files.hasClearing)
        }
    }

    /// If it still can't be done then, it is given up, and the change is made. Later it would delete too much.
    @Test(arguments: Change.allCases) func aLateClearingThatFailsStopsNoChange(change: Change) async throws {
        try await Harness.run { harness in
            let late = try await startLate(harness)
            let (again, pinned) = (late.store, late.pinned)
            try await change.make(again, pinned: pinned, collected: late.collected)
            let all = (change == .copiesNew ? ["new"] : []) + ["cleared", "collected", "pinned"]
            #expect(try await harness.list() == all)
            #expect(!harness.files.hasClearing)
            try allowDeleting(harness)
            try await again.setPinned(true, [pinned])
            try await again.setPinned(false, [pinned])
            try await again.clean(keepsFor: nil, limit: .max)
            _ = try await harness.reopened()
            #expect(try await harness.list() == all)
            // The user can still ask again.
            try await again.clear()
            #expect(try await harness.list() == (change == .takesOut ? [] : ["collected"]))
        }
    }

    /// Gauge is killed on the way: the files are as they were just then.
    @Test func aClearingThatWasCutOffGoesOnAtTheNextStart() async throws {
        try await Harness.run { harness in
            let pinned = try await harness.save("pinned").id
            try await harness.store.setPinned(true, [pinned])
            for number in 0..<450 { try await harness.save("text \(number)") }
            let copy = harness.parent.appending(path: "Killed")
            let from = harness.directory
            let hasCopied = OSAllocatedUnfairLock(initialState: false)
            harness.whenAskedForTime {
                // In the second batch: the first is on the disk, and this one isn't.
                guard
                    let left = try? SQLiteDatabase(url: from.appending(path: ClipStore.fileName))
                        .scalarInteger("SELECT COUNT(*) FROM clips"), left < 451,
                    !hasCopied.withLock({ $0 })
                else { return }
                hasCopied.withLock { $0 = true }
                try? FileManager.default.copyItem(at: from, to: copy)
            }
            try await harness.store.clear()
            harness.whenAskedForTime {}
            let database = try SQLiteDatabase(url: copy.appending(path: ClipStore.fileName))
            let left = try database.scalarInteger("SELECT COUNT(*) FROM clips") ?? 0
            #expect(left > 1)
            #expect(left < 451)
            #expect(ClipFiles(directory: copy).clearing != nil)
            let again = ClipStore(directory: copy)
            try await again.open()
            #expect(try await again.count(.all, kind: nil, matching: "") == 1)
            try await again.setPinned(false, [pinned])
            _ = try await again.save(Harness.copied("new"))
            let third = ClipStore(directory: copy)
            try await third.open()
            #expect(try await third.count(.all, kind: nil, matching: "") == 2)
        }
    }

    /// Saves texts that aren't in the index, and limits all files to what the database takes: room for a copy, and too
    /// little to delete everything at once, as each page that is overwritten is in the log first.
    private static func fillDisk(_ harness: Harness) async throws {
        for number in 0..<100 { try await harness.save("\(number) " + letters(60_000), isSecret: true) }
        #expect(try ClipSchema.emptyLog(of: harness.database()))
        let size = try Data(contentsOf: harness.file).count
        #expect(size > 6_000_000)
        limitFiles(to: rlim_t(size))
    }

    private static func letters(_ count: Int) -> String {
        String((0..<count).map { _ in "abcdefghijklmnopqrstuvwxyz     ".randomElement() ?? " " })
    }

    /// It runs in a process of its own, as the limit is for all of a process.
    @Test func clearingWorksOnANearlyFullDisk() async {
        await #expect(processExitsWith: .success) {
            try await Harness.run { harness in
                try await Self.fillDisk(harness)
                try await harness.store.clear(mayRewrite: false)
                limitFiles(to: .max)
                #expect(try await harness.list().isEmpty)
            }
        }
    }

    /// Else what it took would be missing for the next one too.
    @Test func aChangeWithoutRoomLeavesNothingInTheLog() async {
        await #expect(processExitsWith: .success) {
            try await Harness.run { harness in
                try await Self.fillDisk(harness)
                await #expect(throws: ClipStoreError.self) { try await harness.store.delete(Array(1...100)) }
                #expect(try Data(contentsOf: URL(filePath: harness.file.path + "-wal")).isEmpty)
                try await harness.store.setPinned(true, [1])
                limitFiles(to: .max)
                #expect(try await harness.store.count(.pinned, kind: nil, matching: "") == 1)
            }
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
        var note = Data()
        try await Harness.run { harness in
            try await harness.save("a")
            try harness.noteClearing()
            note = try Data(contentsOf: harness.files.note)
        }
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
