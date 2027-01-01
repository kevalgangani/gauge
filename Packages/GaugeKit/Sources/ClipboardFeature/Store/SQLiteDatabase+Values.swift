import Foundation
import SQLiteKit

/// A value a statement can have in place of a `?`.
protocol SQLiteValue {
    func bind(to statement: SQLiteStatement, at index: Int32) throws
}

extension Int64: SQLiteValue {
    func bind(to statement: SQLiteStatement, at index: Int32) throws { try statement.bind(self, at: index) }
}

extension Int: SQLiteValue {
    func bind(to statement: SQLiteStatement, at index: Int32) throws { try statement.bind(Int64(self), at: index) }
}

extension Bool: SQLiteValue {
    func bind(to statement: SQLiteStatement, at index: Int32) throws {
        try statement.bind(Int64(self ? 1 : 0), at: index)
    }
}

extension Double: SQLiteValue {
    func bind(to statement: SQLiteStatement, at index: Int32) throws { try statement.bind(self, at: index) }
}

extension Date: SQLiteValue {
    /// The seconds since 2001, which is what a date has inside, so the same date comes back.
    func bind(to statement: SQLiteStatement, at index: Int32) throws {
        try statement.bind(timeIntervalSinceReferenceDate, at: index)
    }
}

extension String: SQLiteValue {
    func bind(to statement: SQLiteStatement, at index: Int32) throws { try statement.bind(self, at: index) }
}

extension Data: SQLiteValue {
    func bind(to statement: SQLiteStatement, at index: Int32) throws { try statement.bind(self, at: index) }
}

extension SQLiteDatabase {
    /// Runs one statement that returns no rows, with `values` in place of its `?`s; nil is NULL.
    func run(_ sql: String, _ values: (any SQLiteValue)?...) throws {
        let statement = try statement(sql, values)
        while try statement.step() {}
    }

    /// What `read` makes of each row that `sql` returns.
    func rows<T>(_ sql: String, _ values: (any SQLiteValue)?..., read: (SQLiteStatement) throws -> T) throws -> [T] {
        try rows(sql, values: values, read: read)
    }

    /// As ``rows(_:_:read:)``, for values that are in an array already.
    func rows<T>(_ sql: String, values: [(any SQLiteValue)?], read: (SQLiteStatement) throws -> T) throws -> [T] {
        let statement = try statement(sql, values)
        var rows: [T] = []
        while try statement.step() { rows.append(try read(statement)) }
        return rows
    }

    private func statement(_ sql: String, _ values: [(any SQLiteValue)?]) throws -> SQLiteStatement {
        let statement = try prepare(sql)
        for (index, value) in values.enumerated() {
            if let value {
                try value.bind(to: statement, at: Int32(index + 1))
            } else {
                try statement.bindNull(at: Int32(index + 1))
            }
        }
        return statement
    }
}

extension SQLiteStatement {
    /// The 0-based column `index` of the current row; nil for NULL.
    func optionalText(at index: Int32) -> String? { isNull(at: index) ? nil : text(at: index) }

    /// The 0-based column `index` of the current row; nil for NULL.
    func optionalInt64(at index: Int32) -> Int64? { isNull(at: index) ? nil : int64(at: index) }

    /// The 0-based column `index` of the current row.
    func bool(at index: Int32) -> Bool { int64(at: index) != 0 }
}
