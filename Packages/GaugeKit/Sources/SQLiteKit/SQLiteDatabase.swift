import Foundation
import SQLite3

/// A thin wrapper around one SQLite connection. Not `Sendable`: one actor owns it.
package final class SQLiteDatabase {
    private(set) var handle: OpaquePointer?
    /// What can stop the work that runs now.
    var interrupter: SQLiteInterrupter?

    /// Opens or creates the database at `url`. A `url` of `:memory:` opens one that lives in memory.
    package init(url: URL) throws {
        // `path` would resolve `:memory:` against the current directory and make a file of that name.
        let path = url.relativePath == ":memory:" ? url.relativePath : url.path
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        let code = sqlite3_open_v2(path, &handle, flags, nil)
        guard code == SQLITE_OK else {
            let error = Self.error(code: code, handle: handle)
            sqlite3_close_v2(handle)
            handle = nil
            throw error
        }
    }

    deinit { close() }

    /// Closes the connection; later calls fail.
    package func close() {
        endInterruptible()
        sqlite3_close_v2(handle)
        handle = nil
    }

    /// Runs one or more statements that return no rows.
    package func execute(_ sql: String) throws {
        try check(sqlite3_exec(handle, sql, nil, nil, nil))
    }

    /// Compiles one statement.
    package func prepare(_ sql: String) throws -> SQLiteStatement {
        var statement: OpaquePointer?
        try check(sqlite3_prepare_v2(handle, sql, -1, &statement, nil))
        return SQLiteStatement(statement, database: self)
    }

    /// Runs `body` inside a transaction, committing on success and rolling back if it throws.
    package func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    /// The first column of the first row `sql` returns, or nil when it returns none.
    package func scalarInteger(_ sql: String) throws -> Int64? {
        let statement = try prepare(sql)
        return try statement.step() ? statement.int64(at: 0) : nil
    }

    /// The first column of the first row `sql` returns, as text.
    package func scalarText(_ sql: String) throws -> String? {
        let statement = try prepare(sql)
        return try statement.step() ? statement.text(at: 0) : nil
    }

    /// Throws unless `code` is one of `accepted`.
    package func check(_ code: Int32, accepting accepted: Set<Int32> = [SQLITE_OK]) throws {
        guard accepted.contains(code) else { throw Self.error(code: code, handle: handle) }
    }

    private static func error(code: Int32, handle: OpaquePointer?) -> SQLiteError {
        guard let handle else {
            return SQLiteError(code: code, message: String(cString: sqlite3_errstr(code)))
        }
        return SQLiteError(code: sqlite3_errcode(handle), message: String(cString: sqlite3_errmsg(handle)))
    }
}

/// One compiled statement; finalized when released.
package final class SQLiteStatement {
    /// Tells SQLite to copy a bound value before the call returns.
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let statement: OpaquePointer?
    private let database: SQLiteDatabase

    fileprivate init(_ statement: OpaquePointer?, database: SQLiteDatabase) {
        self.statement = statement
        self.database = database
    }

    deinit { sqlite3_finalize(statement) }

    /// Binds `value` to the 1-based parameter `index`.
    package func bind(_ value: Int64, at index: Int32) throws {
        try database.check(sqlite3_bind_int64(statement, index, value))
    }

    /// Binds `value` to the 1-based parameter `index`.
    package func bind(_ value: Double, at index: Int32) throws {
        try database.check(sqlite3_bind_double(statement, index, value))
    }

    /// Binds `value` to the 1-based parameter `index`.
    package func bind(_ value: String, at index: Int32) throws {
        // `utf8CString` is never empty, so even "" has a pointer and isn't stored as NULL. Its
        // final NUL is left out of the length, which keeps any NUL inside the text.
        try value.utf8CString.withUnsafeBufferPointer { text in
            try database.check(
                sqlite3_bind_text64(
                    statement, index, text.baseAddress, sqlite3_uint64(text.count - 1), Self.transient,
                    UInt8(SQLITE_UTF8)))
        }
    }

    /// Binds `value` to the 1-based parameter `index`.
    package func bind(_ value: Data, at index: Int32) throws {
        // Empty data may have no pointer, and SQLite stores NULL for a null one.
        guard !value.isEmpty else { return try database.check(sqlite3_bind_zeroblob(statement, index, 0)) }
        try value.withUnsafeBytes { bytes in
            try database.check(
                sqlite3_bind_blob64(statement, index, bytes.baseAddress, sqlite3_uint64(bytes.count), Self.transient))
        }
    }

    /// Binds NULL to the 1-based parameter `index`.
    package func bindNull(at index: Int32) throws {
        try database.check(sqlite3_bind_null(statement, index))
    }

    /// Advances; true while a row is available, false when done.
    @discardableResult
    package func step() throws -> Bool {
        let code = sqlite3_step(statement)
        try database.check(code, accepting: [SQLITE_ROW, SQLITE_DONE])
        return code == SQLITE_ROW
    }

    /// Rewinds the statement and clears its bindings so it can run again.
    package func reset() throws {
        try database.check(sqlite3_reset(statement))
        try database.check(sqlite3_clear_bindings(statement))
    }

    /// The 0-based column `index` of the current row.
    package func int64(at index: Int32) -> Int64 { sqlite3_column_int64(statement, index) }

    /// The 0-based column `index` of the current row.
    package func double(at index: Int32) -> Double { sqlite3_column_double(statement, index) }

    /// The 0-based column `index` of the current row.
    package func text(at index: Int32) -> String {
        guard let text = sqlite3_column_text(statement, index) else { return "" }
        let count = Int(sqlite3_column_bytes(statement, index))
        // Bytes that aren't UTF-8 are repaired rather than losing the whole text to nil.
        // swiftlint:disable:next optional_data_string_conversion
        return String(decoding: UnsafeBufferPointer(start: text, count: count), as: UTF8.self)
    }

    /// The 0-based column `index` of the current row; empty for NULL.
    package func data(at index: Int32) -> Data {
        guard let bytes = sqlite3_column_blob(statement, index) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, index)))
    }

    /// True when the 0-based column `index` of the current row is NULL.
    package func isNull(at index: Int32) -> Bool {
        sqlite3_column_type(statement, index) == SQLITE_NULL
    }
}
