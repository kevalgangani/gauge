import Testing

@testable import SystemKit

/// What an app's row knows about the processes added up in it.
struct ProcessBreakdownTests {
    /// Chrome's main process and four helpers, and a tool on its own.
    private let owners = FakeProcessTree(
        [.init(pid: 10, path: Paths.chromeMain), .init(pid: 20, path: "/bin/zsh")]
            + (11...14).map { .init(pid: $0, path: Paths.chromeHelper, parent: 10) }
    ).directory.owners()

    private func rows(_ values: [Int32: Int], byApp: Bool = true, limit: Int = 5) -> [ProcessListRow<Int>] {
        owners.rows(
            for: values.map { ProcessSample(pid: $0.key, name: "p\($0.key)", value: $0.value) }, byApp: byApp,
            limit: limit, adding: +, rankedBy: { $0 })
    }

    @Test func theThreeHighestAreNamedAndTheRestAddedUp() throws {
        let row = try #require(rows([10: 3, 11: 5, 12: 1, 13: 4, 14: 2]).first)
        #expect(row.breakdown.members.map(\.value) == [5, 4, 3])
        #expect(row.breakdown.members.map(\.name) == ["p11", "p13", "p10"])
        #expect(row.breakdown.members.map(\.id) == [11, 13, 10])
        #expect(row.breakdown.otherCount == 2)
        #expect(row.breakdown.otherValue == 3)
        #expect(row.breakdown.members.map(\.value).reduce(0, +) + 3 == row.value)
    }

    @Test func threeOrFewerLeaveNoOthers() throws {
        let row = try #require(rows([10: 3, 11: 5]).first)
        #expect(row.breakdown.members.map(\.value) == [5, 3])
        #expect(row.breakdown.otherCount == 0)
        #expect(row.breakdown.otherValue == nil)
    }

    @Test func equalProcessesKeepTheOrderOfTheirPids() throws {
        let row = try #require(rows([13: 1, 10: 1, 12: 1, 11: 1]).first)
        #expect(row.breakdown.members.map(\.id) == [10, 11, 12])
    }

    /// Its one process is the row itself, so there is nothing to add.
    @Test func aSingleProcessHasNoBreakdown() {
        #expect(rows([10: 3]).first?.breakdown.isEmpty == true)
        #expect(rows([20: 3]).first?.breakdown.isEmpty == true)
        #expect(rows([10: 3, 11: 5], byApp: false).filter { !$0.breakdown.isEmpty }.isEmpty)
    }

    /// Only the rows that are kept need one.
    @Test func eachAppHasItsOwn() {
        let result = rows([10: 1, 11: 1, 20: 9])
        #expect(result.map(\.subject.name) == ["p20", "Google Chrome"])
        #expect(result.map(\.breakdown.members.count) == [0, 2])
    }

    @Test func aRowMadeWithoutOneHasNone() {
        let row = ProcessListRow(subject: ProcessSubject(pid: 1, name: "a"), value: 1)
        #expect(row.breakdown.isEmpty)
    }
}
