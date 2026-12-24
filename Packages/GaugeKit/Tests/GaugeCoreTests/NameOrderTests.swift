import GaugeCore
import Testing

@Suite struct NameOrderTests {
    @Test func namesAreSortedAsFinderDoes() {
        let names = ["Disk 10", "backup", "Disk 2", "Archive"]
        #expect(names.sortedByName(\.self, id: \.self) == ["Archive", "backup", "Disk 2", "Disk 10"])
    }

    /// From a dictionary they come in another order each time.
    @Test func equalNamesStandByTheirID() {
        for ids in [["b", "a", "c"], ["c", "b", "a"], ["a", "c", "b"]] {
            #expect(ids.sortedByName({ _ in "Untitled" }, id: \.self) == ["a", "b", "c"])
        }
        #expect(NameOrder.isBefore(("Mail", "z"), ("Safari", "a")) && !NameOrder.isBefore(("Mail", "a"), ("Mail", "a")))
    }
}
