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
        try await clearAll(mayRewrite: mayRewrite, since: request ?? interrupter.request())
    }

    private func clearAll(mayRewrite: Bool, since request: SQLiteInterrupter.Request) throws {
        let highest = try reading { try $0.scalarInteger("SELECT MAX(id) FROM clips") } ?? 0
        let clearing = ClipFiles.Clearing(highest: highest, token: .random(in: 1 ... .max))
        do {
            try files.noteClearing(clearing)
        } catch {
            // It works without, unless Gauge ends now.
            ClipFiles.logger.error("Couldn't note the clearing: \((error as NSError).code, privacy: .public)")
        }
        do {
            try carryOut(clearing)
        } catch {
            // The user is told, and decides whether to ask again.
            noteClearing()
            throw error
        }
        if mayRewrite { interrupter.accepting(since: request) { rewrite() } }
    }

    /// Deletes what was there when `clearing` was asked for.
    private func carryOut(_ clearing: ClipFiles.Clearing) throws {
        try changing { database, edit in
            let ids = try database.rows("SELECT id FROM clips WHERE \(Self.isLoose) AND id <= ?", clearing.highest) {
                $0.int64(at: 0)
            }
            try remove(ids, in: database, &edit)
            // What was deleted before is cleared too.
            if try edit.erases || database.scalarInteger(ClipSchema.owesRewrite) != nil {
                try ClipSchema.oweClearing(clearing.token, since: now(), in: database)
            }
        }
        files.removeUnsupported()
        hasRewriteFailed = false
        noteClearing()
    }

    /// Carries out a clearing that was asked for and didn't come to its deletion, as Gauge ended. Nothing if there is
    /// none. If it fails, the note stays, and the next cleaning that may rewrite tries again.
    func resumeClearing() {
        do {
            let done = try reading { try $0.scalarInteger(ClipSchema.owesClearing) }
            if let clearing = files.clearing, clearing.token != done { try carryOut(clearing) } else { noteClearing() }
        } catch {
            ClipFiles.logger.error("Couldn't clear the history: \(String(describing: error), privacy: .public)")
        }
    }

    /// Makes the note, and what is known without the file, say what the file says: that the rest of a clearing is to
    /// be done, or nothing.
    func noteClearing() {
        do {
            let since = try reading { try $0.scalarInteger(ClipSchema.clearingSince) }
            clearingSince.withLock { $0 = since.map { Date(timeIntervalSinceReferenceDate: Double($0)) } }
            if since == nil {
                files.endClearing()
            } else if !files.hasClearing || files.clearing != nil {
                try files.noteClearing(nil)
            }
        } catch {
            ClipFiles.logger.error("Couldn't note the clearing: \(String(describing: error), privacy: .public)")
        }
    }

    /// For how many seconds a clearing has been owed; nil when none is.
    nonisolated var clearingAge: TimeInterval? {
        // The clock may have been moved.
        clearingSince.withLock { $0 }.map { abs(now().timeIntervalSince($0)) }
    }

    /// Whether something of a clearing may be left to do. It opens nothing.
    nonisolated var mayOweClearing: Bool { clearingAge != nil || files.hasClearing }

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
