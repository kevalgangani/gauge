import Foundation
import SQLiteKit

/// Why the store couldn't do something. It has codes only: a message of SQLite can quote what was copied.
enum ClipStoreError: Error, Equatable {
    /// The store wasn't opened.
    case notOpen
    /// The item isn't there any more.
    case notFound
    /// SQLite failed with this result code.
    case database(code: Int32)
    /// A file or folder couldn't be read or written, with Cocoa's code.
    case file(code: Int)

    /// Runs `body`, throwing what fails in it as a `ClipStoreError`. What the store itself says passes through.
    static func translating<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as SQLiteError {
            throw ClipStoreError.database(code: error.code)
        } catch let error as CocoaError {
            throw ClipStoreError.file(code: error.errorCode)
        }
    }

    /// Whether SQLite says that the file is damaged or isn't a database at all.
    var isCorruption: Bool {
        guard case .database(let code) = self else { return false }
        return SQLiteError(code: code, message: "").isCorruption
    }

    /// Whether SQLite may have had no room to write.
    var mayLackRoom: Bool {
        guard case .database(let code) = self else { return false }
        return SQLiteError(code: code, message: "").mayLackRoom
    }

    /// Whether SQLite was told to stop.
    var isInterruption: Bool {
        guard case .database(let code) = self else { return false }
        return SQLiteError(code: code, message: "").isInterruption
    }
}
