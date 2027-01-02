import Foundation
import SQLiteKit

/// Why the history couldn't be cleared, as far as the user can do something about it.
enum ClearingFailure: Equatable, Sendable {
    /// There may be no room on the disk.
    case noRoom
    /// Anything else. Asking again may work.
    case other

    init(_ error: any Error) {
        self = (error as? ClipStoreError)?.mayLackRoom == true ? .noRoom : .other
    }
}

/// Why the store couldn't do something. It has codes only: a message of SQLite can quote what was copied.
enum ClipStoreError: Error, Equatable {
    /// The store wasn't opened.
    case notOpen
    /// The item or the collection isn't there any more.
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

    /// Whether there may have been no room to write.
    var mayLackRoom: Bool {
        switch self {
        case .database(let code): SQLiteError(code: code, message: "").mayLackRoom
        case .file(let code): code == CocoaError.fileWriteOutOfSpace.rawValue
        case .notOpen, .notFound: false
        }
    }

    /// Whether another connection was in the way, which passes.
    var isBusy: Bool {
        guard case .database(let code) = self else { return false }
        return SQLiteError(code: code, message: "").isBusy
    }

    /// Whether SQLite was told to stop.
    var isInterruption: Bool {
        guard case .database(let code) = self else { return false }
        return SQLiteError(code: code, message: "").isInterruption
    }
}
