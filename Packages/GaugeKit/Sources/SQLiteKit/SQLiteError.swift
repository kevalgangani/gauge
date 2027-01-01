import SQLite3

/// A failure reported by SQLite.
package struct SQLiteError: Error, Equatable {
    /// SQLite's result code.
    package let code: Int32
    /// SQLite's message, or the caller's for a failure it found itself.
    package let message: String

    /// A failure with SQLite's result `code` and `message`.
    package init(code: Int32, message: String) {
        self.code = code
        self.message = message
    }

    /// A corruption error with `message`, for damage SQLite reports as text (such as `quick_check`).
    package static func corruption(_ message: String) -> SQLiteError {
        SQLiteError(code: SQLITE_CORRUPT, message: message)
    }

    /// A can't-open error with `message`, for failures outside SQLite (such as creating the folder).
    package static func cantOpen(_ message: String) -> SQLiteError {
        SQLiteError(code: SQLITE_CANTOPEN, message: message)
    }

    /// What a statement fails with that was told to stop.
    package static let interrupted = SQLiteError(code: SQLITE_INTERRUPT, message: "")

    /// There is no room on the volume.
    package static let full = SQLiteError(code: SQLITE_FULL, message: "")

    /// True when SQLite was told to stop.
    package var isInterruption: Bool { code & 0xFF == SQLITE_INTERRUPT }

    /// True when there may have been no room: some volumes only say that writing failed.
    package var mayLackRoom: Bool { [SQLITE_FULL, SQLITE_IOERR].contains(code & 0xFF) }

    /// True when another connection was in the way.
    package var isBusy: Bool { code & 0xFF == SQLITE_BUSY }

    /// True when SQLite says the file is damaged or isn't a database at all.
    package var isCorruption: Bool {
        let primary = code & 0xFF
        return primary == SQLITE_CORRUPT || primary == SQLITE_NOTADB
    }
}
