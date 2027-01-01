import Foundation
import SQLiteKit

/// Clear History. What the user saw go is to be gone from the file soon, also when Gauge ends on the way.
///
/// First a note is put beside the database, then the items are deleted together with a mark in the database that the
/// rewrite is owed, and the rewrite takes away both. The mark is what counts; see ``ClipFiles/Clearing``.
extension ClipStore {
    /// Deletes all but what is pinned or in a collection, and the history of a newer Gauge that was moved aside.
    /// Then the file is rewritten, so nothing of it is left there. If that gives way, ``finishClearing(since:)`` and
    /// the next cleaning do it, however short ago the last one was.
    ///
    /// `mayRewrite`: whether that is done at once. `request`: as for a cleaning.
    nonisolated(nonsending) func clear(
        mayRewrite: Bool = true, since request: SQLiteInterrupter.Request? = nil
    ) async throws {
        try await clearAll(countClearing(), mayRewrite: mayRewrite, since: request ?? interrupter.request())
    }

    /// Opens the history if need be and clears it, without the rewrite. That is one turn of the store, so nothing that
    /// is asked for later comes before it. Also says whether it was open. `number`: what ``countClearing()`` gave when
    /// the user asked for it.
    func openAndClear(_ number: Int) -> (wasOpen: Bool, result: Result<Void, any Error>) {
        let wasOpen = isOpen
        let result = Result {
            try open()
            try clearAll(number, mayRewrite: false, since: interrupter.request())
        }
        return (wasOpen, result)
    }

    private func clearAll(
        _ number: Int, mayRewrite: Bool, since request: SQLiteInterrupter.Request
    ) throws {
        do {
            let clearing = try newClearing()
            // It has all that one from before would have deleted.
            pendingClearing = clearing
            do {
                try ClipStoreError.translating { try files.noteClearing(clearing) }
            } catch {
                // It works without, unless Gauge ends now.
                ClipFiles.logger.error("Couldn't note the clearing: \(Self.code(of: error), privacy: .public)")
            }
            try carryOut(clearing)
            lastCleared = max(lastCleared, number)
        } catch {
            refuseClearing()
            throw error
        }
        if mayRewrite { interrupter.accepting(since: request) { rewrite() } }
    }

    /// A clearing of all that is there now.
    private func newClearing() throws -> ClipFiles.Clearing {
        if try reading({ try $0.scalarInteger(ClipSchema.identity) }) == nil {
            try reading { try ClipSchema.identify(as: .random(in: 1 ... .max), in: $0) }
            // So that is on the disk before a note refers to it.
            emptyLog()
        }
        return try reading { database in
            let last = try database.scalarInteger(ClipSchema.lastClearing) ?? 0
            return ClipFiles.Clearing(
                database: try database.scalarInteger(ClipSchema.identity) ?? 0,
                number: max(last, refusedClearing ?? 0, pendingClearing?.number ?? 0) + 1,
                highest: try database.scalarInteger("SELECT MAX(id) FROM clips") ?? 0)
        }
    }

    /// Deletes what was there when `clearing` was asked for, a part at a time. If it ends on the way, what is deleted
    /// stays so, and the note still asks for the rest.
    private func carryOut(_ clearing: ClipFiles.Clearing) throws {
        isCarryingOut = true
        defer { isCarryingOut = false }
        while try !deleteBatch(of: clearing) {}
        pendingClearing = nil
        files.removeUnsupported()
        hasRewriteFailed = false
        settleNote()
    }

    /// Deletes some items, and with the last of them writes down that the clearing is done. Whether it is.
    private func deleteBatch(of clearing: ClipFiles.Clearing) throws -> Bool {
        try changing { database, edit in
            let found = try database.rows(
                "SELECT id FROM clips WHERE \(Self.isLoose) AND id <= ? ORDER BY id LIMIT ?", clearing.highest,
                Self.batch.count
            ) { $0.int64(at: 0) }
            let batch = try firstBatch(of: found[...], in: database)
            try checkRoom(toDelete: batch, in: database)
            try remove(batch, in: database, &edit)
            // What was deleted before is cleared too.
            if try edit.erases || database.scalarInteger(ClipSchema.owesRewrite) != nil {
                try ClipSchema.oweClearing(since: now(), in: database)
            }
            let isDone = batch.count == found.count && found.count < Self.batch.count
            if isDone { try ClipSchema.settleClearing(clearing.number, in: database) }
            return isDone
        }
    }

    /// The user is told that it failed, or only worked in part, and decides whether to ask again. So it isn't done
    /// later.
    private func refuseClearing() {
        if let pendingClearing { refusedClearing = pendingClearing.number }
        pendingClearing = nil
        settleNote()
        // It couldn't be emptied. Without it the rest of an earlier one is still known once the database is open.
        if files.clearing != nil { files.endClearing() }
    }

    // MARK: After a start

    /// Reads from the note whether a clearing is to be carried out.
    func loadClearing() {
        pendingClearing = files.clearing.flatMap { $0.number > refusedClearing ?? 0 ? $0 : nil }
    }

    /// Carries out a clearing that was asked for and didn't come to its deletion, as Gauge ended. Nothing if there is
    /// none, or if it is of another database or done. If it fails, it is still to be done.
    func carryOutPending() throws {
        guard !isCarryingOut else { return }
        // Opening finds the note.
        if wasOpened, !isOpen { try open() }
        guard let clearing = pendingClearing else { return }
        if try isDue(clearing) {
            try carryOut(clearing)
            onLateClearing.withLock { $0 }.run(nil)
        } else {
            pendingClearing = nil
            settleNote()
        }
    }

    /// Whether `clearing` is of this database and isn't done.
    private func isDue(_ clearing: ClipFiles.Clearing) throws -> Bool {
        try reading { database in
            try database.scalarInteger(ClipSchema.identity) == clearing.database
                && clearing.number > database.scalarInteger(ClipSchema.lastClearing) ?? 0
        }
    }

    /// The same before a change. If it fails, it is given up and the user is told: it may need more room than the
    /// change, and after that it would delete too much. Only while another connection is in the way it is kept, and the
    /// change fails, as it would without it.
    func settlePending() throws {
        do {
            try carryOutPending()
        } catch {
            guard isOpen, let clearing = pendingClearing, (error as? ClipStoreError)?.isBusy != true else {
                throw error
            }
            ClipFiles.logger.error("Gave up clearing the history: \(Self.code(of: error), privacy: .public)")
            // The database may have been damaged, and another one have taken its place.
            let isRefused = (try? isDue(clearing)) ?? true
            refuseClearing()
            if isRefused { onLateClearing.withLock { $0 }.run(ClearingFailure(error)) }
        }
    }

    /// The same where nobody waits for it. If it fails, the next cleaning that may rewrite tries again, and the next
    /// change for the last time.
    func resumeClearing() {
        lateFailure = nil
        do {
            try carryOutPending()
        } catch {
            if (error as? ClipStoreError)?.isBusy != true { lateFailure = ClearingFailure(error) }
            ClipFiles.logger.error("Couldn't clear the history: \(Self.code(of: error), privacy: .public)")
        }
        settleNote()
    }

    /// Makes the note, and what is known without the file, say what the database says: that the rest of a clearing is
    /// to be done, or nothing. The note of one that is still to be carried out stays.
    func settleNote() {
        do {
            let since = try reading { try $0.scalarInteger(ClipSchema.clearingSince) }
            clearingSince.withLock { $0 = since.map { Date(timeIntervalSinceReferenceDate: Double($0)) } }
            guard pendingClearing == nil else { return }
            if since == nil {
                files.endClearing()
            } else if !files.hasClearing || files.clearing != nil {
                try ClipStoreError.translating { try files.noteClearing(nil) }
            }
        } catch {
            ClipFiles.logger.error("Couldn't note the clearing: \(Self.code(of: error), privacy: .public)")
        }
    }

    /// What the log may have of `error`: the rest can have the user's name in a path.
    private static func code(of error: any Error) -> String {
        (error as? ClipStoreError).map(String.init(describing:)) ?? String((error as NSError).code)
    }

    // MARK: The rest

    /// For how many seconds a clearing has been owed; nil when none is.
    nonisolated var clearingAge: TimeInterval? {
        // The clock may have been moved.
        clearingSince.withLock { $0 }.map { abs(now().timeIntervalSince($0)) }
    }

    /// Whether something of a clearing may be left to do. It opens nothing.
    nonisolated var mayOweClearing: Bool { clearingAge != nil || files.hasClearing }

    /// Whether something of a clearing is left to do. A note alone doesn't say so once the history is open: it may be
    /// one that can't be taken away.
    var isClearingLeft: Bool { isOpen ? pendingClearing != nil || clearingAge != nil : mayOweClearing }

    /// Why the clearing that is still to be carried out failed; nil when there is none.
    var failureOfPending: ClearingFailure? { pendingClearing == nil ? nil : lateFailure }

    /// Whether a ``clear(mayRewrite:since:)`` gave way before the file was rewritten, and that can be done now. After
    /// a failure, as on a full disk, it waits like any other.
    var isClearingOwed: Bool {
        guard !hasRewriteFailed || isRewriteDue else { return false }
        return (try? reading { try $0.scalarInteger(ClipSchema.owesClearing) }) != nil
    }

    /// Does what is left of a clearing, if anything can be done now, and no other cleaning. `request`: as for a
    /// cleaning.
    nonisolated(nonsending) func finishClearing(since request: SQLiteInterrupter.Request? = nil) async throws {
        try await finish(since: request ?? interrupter.request())
    }

    private func finish(since request: SQLiteInterrupter.Request) throws {
        try Task.checkCancellation()
        resumeClearing()
        guard isClearingOwed else { return }
        interrupter.accepting(since: request) { rewrite() }
        try removeLostFiles()
    }
}
