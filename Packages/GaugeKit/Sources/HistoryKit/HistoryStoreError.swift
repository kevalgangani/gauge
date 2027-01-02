import SQLiteKit

/// A failure reported by SQLite.
public enum HistoryStoreError: Error, Equatable {
    /// SQLite's result code and message.
    case sqlite(code: Int32, message: String)

    /// The same failure, as history's callers see it.
    init(_ error: SQLiteError) {
        self = .sqlite(code: error.code, message: error.message)
    }

    /// A corruption error with `message`, for damage SQLite reports as text (such as `quick_check`).
    static func corruption(_ message: String) -> HistoryStoreError { HistoryStoreError(.corruption(message)) }

    /// A can't-open error with `message`, for failures outside SQLite (such as creating the folder).
    static func cantOpen(_ message: String) -> HistoryStoreError { HistoryStoreError(.cantOpen(message)) }

    /// True when SQLite says the file is damaged or isn't a database at all.
    var isCorruption: Bool {
        guard case .sqlite(let code, let message) = self else { return false }
        return SQLiteError(code: code, message: message).isCorruption
    }

    /// Runs `body`, throwing what SQLite reports in it as a `HistoryStoreError`.
    static func translating<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as SQLiteError {
            throw HistoryStoreError(error)
        }
    }
}
