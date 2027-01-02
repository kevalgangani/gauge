import Foundation
import SQLiteKit

/// Opening the database, and getting over a damaged one.
extension ClipStore {
    func openDatabase() throws -> SQLiteDatabase {
        do {
            return try files.openDatabase()
        } catch let error as SQLiteError where error.isCorruption {
            return try recoveredDatabase().database
        }
    }

    /// The damaged database with the search's index made anew, or an empty one when more than that is damaged. It is
    /// kept after any other error, such as a full disk.
    func recoveredDatabase() throws -> (database: SQLiteDatabase, isWhole: Bool) {
        do {
            try files.rebuildDatabase(fillIndex(of:))
            let database = try files.openDatabase()
            ClipFiles.logger.notice("The index of the history was damaged and is made anew")
            return (database, true)
        } catch let error as SQLiteError where error.isCorruption {
            ClipFiles.logger.error("The history is damaged, starting a new one: \(error.code, privacy: .public)")
            return (try files.replaceDatabase(), false)
        }
    }

    private func fillIndex(of database: SQLiteDatabase) throws {
        var edit = Edit()
        for id in try database.rows("SELECT id FROM clips", read: { $0.int64(at: 0) }) {
            try index(id, in: database, &edit)
        }
    }
}
