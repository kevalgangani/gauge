import Foundation
import SQLiteKit
import Testing

/// Pins that only what may be stopped is stopped, whenever that is asked for.
@Suite struct SQLiteInterrupterTests {
    /// Work that was asked for and hasn't begun is stopped too, but none that is asked for later.
    @Test func aCallBeforeTheWorkBeginsCountsForWhatWasAskedFor() {
        let interrupter = SQLiteInterrupter()
        let before = interrupter.request()
        interrupter.interrupt()
        #expect(!interrupter.isStopped)
        let after = interrupter.request()
        #expect(interrupter.accepting(since: before) { interrupter.isStopped })
        #expect(!interrupter.accepting(since: after) { interrupter.isStopped })
        #expect(!interrupter.accepting { interrupter.isStopped })
    }

    /// Takes a second or more.
    private static let long = """
        WITH RECURSIVE number(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM number LIMIT 20000000)
        SELECT MAX(i) FROM number
        """
    private static let short = long.replacingOccurrences(of: "20000000", with: "2000")

    private func database() throws -> SQLiteDatabase {
        try SQLiteDatabase(url: URL(filePath: ":memory:", relativeTo: nil))
    }

    @Test func aRunningStatementStops() throws {
        let database = try database()
        let interrupter = SQLiteInterrupter()
        let start = ContinuousClock.now
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { interrupter.interrupt() }
        #expect(throws: SQLiteError.self) {
            try interrupter.accepting {
                try database.interruptible(by: interrupter) { try database.execute(Self.long) }
            }
        }
        let time = ContinuousClock.now - start
        #expect(time >= .milliseconds(50))
        #expect(!interrupter.isStopped)
        #expect(try database.scalarInteger(Self.short) == 2_000)
    }

    /// SQLite itself forgets a call that comes when no statement runs.
    @Test func aCallBetweenTwoStatementsCounts() throws {
        let database = try database()
        let interrupter = SQLiteInterrupter()
        let error = #expect(throws: SQLiteError.self) {
            try interrupter.accepting {
                try database.interruptible(by: interrupter) {
                    #expect(try database.scalarInteger("SELECT 1") == 1)
                    interrupter.interrupt()
                    try database.execute(Self.long)
                }
            }
        }
        #expect(error?.isInterruption == true)
        #expect(try database.scalarInteger(Self.short) == 2_000)
    }

    @Test func aCallBeforeItStartsCounts() throws {
        let database = try database()
        let interrupter = SQLiteInterrupter()
        var hasRun = false
        let error = #expect(throws: SQLiteError.self) {
            try interrupter.accepting {
                interrupter.interrupt()
                #expect(interrupter.isStopped)
                // What can't be stopped goes on.
                #expect(try database.scalarInteger(Self.short) == 2_000)
                try database.interruptible(by: interrupter) { hasRun = true }
            }
        }
        #expect(error?.isInterruption == true)
        #expect(!hasRun)
    }

    @Test func aCallWithNothingToStopIsForgotten() throws {
        let database = try database()
        let interrupter = SQLiteInterrupter()
        interrupter.interrupt()
        #expect(!interrupter.isStopped)
        let result = try interrupter.accepting {
            try database.interruptible(by: interrupter) { try database.scalarInteger(Self.short) }
        }
        #expect(result == 2_000)
    }

    /// Calls come all the time from another thread, also while the connection is closed.
    @Test func nothingElseStops() throws {
        let interrupter = SQLiteInterrupter()
        let thread = Thread { while !Thread.current.isCancelled { interrupter.interrupt() } }
        thread.start()
        defer { thread.cancel() }
        var stopped = 0
        for number in 0..<2_000 {
            let database = try database()
            do {
                try interrupter.accepting {
                    try database.interruptible(by: interrupter) {
                        // The short one often ends just when the call comes.
                        try database.execute(number.isMultiple(of: 2) ? Self.short : Self.long)
                    }
                }
            } catch let error as SQLiteError where error.isInterruption {
                stopped += 1
            }
            #expect(try database.scalarInteger(Self.short) == 2_000)
            if Bool.random() { database.close() }
        }
        #expect(stopped >= 1_000)
    }

    @Test func itIsSafeWhenClosedMeanwhile() throws {
        let database = try database()
        let interrupter = SQLiteInterrupter()
        #expect(throws: SQLiteError.self) {
            try interrupter.accepting {
                try database.interruptible(by: interrupter) {
                    database.close()
                    interrupter.interrupt()
                    try database.execute(Self.short)
                }
            }
        }
    }
}
