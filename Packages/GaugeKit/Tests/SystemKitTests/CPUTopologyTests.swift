import Testing

@testable import SystemKit

/// Pins which cores are of which kind, as macOS reports them. The levels are what `sysctl` says on
/// these chips; for the M5 family from machines of other people, in 2026.
@Suite struct CPUTopologyTests {
    /// `levels` come from the fastest, as macOS lists them. `types` has the I/O Registry's letter for
    /// each core in turn.
    private func topology(
        _ levels: [(name: String?, count: Int?)], types: String = "", logicalCores: Int? = nil
    ) -> CPUTopology {
        CPUTopology.make(
            brand: "Test", levels: levels.map { CPUTopology.ReportedLevel(name: $0.name, coreCount: $0.count) },
            clusterTypes: types.map(String.init),
            logicalCores: logicalCores ?? levels.compactMap(\.count).reduce(0, +))
    }

    private func group(_ kind: CoreKind, _ cores: Range<Int>) -> CPUTopology.CoreGroup {
        CPUTopology.CoreGroup(kind: kind, cores: Array(cores))
    }

    // MARK: Chips

    @Test func theM4Max() {
        let chip = topology([("Performance", 10), ("Efficiency", 4)], types: "EEEEPPPPPPPPPP")
        #expect(chip.groups == [group(.efficiency, 0..<4), group(.performance, 4..<14)])
        #expect(chip.coreCount == 14)
    }

    /// As many of one kind as of the other, so only the letters tell which is which.
    @Test func theM1() {
        let levels: [(name: String?, count: Int?)] = [("Performance", 4), ("Efficiency", 4)]
        #expect(
            topology(levels, types: "EEEEPPPP").groups == [group(.efficiency, 0..<4), group(.performance, 4..<8)])
        #expect(
            topology(levels, types: "PPPPEEEE").groups == [group(.efficiency, 4..<8), group(.performance, 0..<4)])
    }

    /// Two chips in one: the cores of each kind aren't next to each other.
    @Test func theM1Ultra() {
        let chip = topology([("Performance", 16), ("Efficiency", 4)], types: "EEPPPPPPPPEEPPPPPPPP")
        #expect(chip.groups.map(\.kind) == [.efficiency, .performance])
        #expect(chip.groups[0].cores == [0, 1, 10, 11])
        #expect(chip.groups[1].cores == Array(2..<10) + Array(12..<20))
    }

    @Test func theM5() {
        let chip = topology([("Super", 4), ("Efficiency", 6)], types: "EEEEEEPPPP")
        #expect(chip.groups == [group(.efficiency, 0..<6), group(.super, 6..<10)])
    }

    /// Its performance cores are the slower ones. 1.7.0 called them "Efficiency". Nobody has written
    /// down their letters or their order, and neither matters: the numbers of cores differ.
    @Test(arguments: [(6, 12), (5, 10)], ["PM", "MP", "SP", "XY"])
    func theM5ProAndMax(counts: (fast: Int, slow: Int), letters: String) {
        let levels: [(name: String?, count: Int?)] = [("Super", counts.fast), ("Performance", counts.slow)]
        let (first, second) = (String(letters.prefix(1)), String(letters.suffix(1)))
        let all = counts.fast + counts.slow
        let slowFirst = String(repeating: first, count: counts.slow) + String(repeating: second, count: counts.fast)
        #expect(
            topology(levels, types: slowFirst).groups
                == [group(.performance, 0..<counts.slow), group(.super, counts.slow..<all)])
        let fastFirst = String(repeating: first, count: counts.fast) + String(repeating: second, count: counts.slow)
        #expect(
            topology(levels, types: fastFirst).groups
                == [group(.performance, counts.fast..<all), group(.super, 0..<counts.fast)])
    }

    // MARK: Without the letters

    /// Then the slowest come first, as on every chip where the order is known, but for the Ultras.
    @Test(arguments: ["", "EEE", "EEEEEEEEEEEEEE", "EEEEPPPPPPPPPX"])
    func withoutUsableLettersTheSlowestComeFirst(types: String) {
        #expect(
            topology([("Performance", 10), ("Efficiency", 4)], types: types).groups
                == [group(.efficiency, 0..<4), group(.performance, 4..<14)])
    }

    /// "P" could stand for either here, so the letters don't count.
    @Test func lettersThatCouldMeanEitherAreNotGuessed() {
        let chip = topology([("Super", 6), ("Performance", 6)], types: "PPPPPPMMMMMM")
        #expect(chip.groups == [group(.performance, 0..<6), group(.super, 6..<12)])
        let sameLetter = topology([("Peak", 4), ("Performance", 4)], types: "PPPPQQQQ")
        #expect(sameLetter.groups == [group(.performance, 0..<4), group(.other("Peak"), 4..<8)])
    }

    // MARK: Other numbers of kinds

    @Test func threeKinds() {
        let levels: [(name: String?, count: Int?)] = [("Super", 2), ("Performance", 6), ("Efficiency", 4)]
        let expected = [group(.efficiency, 0..<4), group(.performance, 4..<10), group(.super, 10..<12)]
        #expect(topology(levels).groups == expected)
        #expect(topology(levels, types: "EEEEMMMMMMPP").groups == expected)
    }

    @Test func oneKind() {
        let chip = topology([("Performance", 8)], types: "PPPPPPPP")
        #expect(chip.groups == [group(.performance, 0..<8)])
    }

    /// A kind Gauge doesn't know keeps macOS's name for it.
    @Test func aNewKindKeepsItsName() {
        let chip = topology([("Turbo", 2), ("Performance", 6)])
        #expect(chip.groups == [group(.performance, 0..<6), group(.other("Turbo"), 6..<8)])
    }

    // MARK: Kinds that can't be told

    @Test func withoutNamesTheCoresAreOneGroup() {
        for name in [nil, ""] {
            let chip = topology([("Performance", 4), (name, 4)], types: "EEEEPPPP")
            #expect(chip.groups == [group(.unknown, 0..<8)])
        }
    }

    /// As in a virtual Mac, or if the levels ever leave cores out: a wrong name is worse than none.
    @Test func levelsThatDoNotAddUpAreIgnored() {
        for levels in [[], [(nil, nil)], [("Performance", 0)], [("Performance", 4), ("Efficiency", 2)]]
            as [[(name: String?, count: Int?)]]
        {
            #expect(topology(levels, logicalCores: 8).groups == [group(.unknown, 0..<8)])
        }
        // A level without cores is no level.
        #expect(
            topology([("Performance", 8), ("Efficiency", 0)]).groups == [group(.performance, 0..<8)])
    }

    /// The numbers that are left add up here, but one of the names belongs to none of them.
    @Test func aLevelWithoutANumberLeavesTheCoresUnnamed() {
        let levels: [(name: String?, count: Int?)] = [("Super", nil), ("Performance", 12), ("Efficiency", 4)]
        #expect(topology(levels, logicalCores: 16).groups == [group(.unknown, 0..<16)])
        #expect(topology(levels, types: "EEEEPPPPPPPPPPPP").groups == [group(.unknown, 0..<16)])
    }

    /// Nobody could tell two groups of one name apart, nor could the dropdown.
    @Test func twoLevelsOfOneNameLeaveTheCoresUnnamed() {
        let levels: [(name: String?, count: Int?)] = [("Performance", 4), ("Performance", 6)]
        #expect(topology(levels).groups == [group(.unknown, 0..<10)])
        #expect(topology(levels, types: "MMMMMMPPPP").groups == [group(.unknown, 0..<10)])
        // A level without cores isn't one of them.
        #expect(topology([("Performance", 0), ("Performance", 6)]).groups == [group(.performance, 0..<6)])
    }

    @Test func aChipWithoutANameIsAppleSilicon() {
        for brand in [nil, ""] {
            #expect(
                CPUTopology.make(brand: brand, levels: [], clusterTypes: [], logicalCores: 4).chipName
                    == "Apple Silicon")
        }
    }

    // MARK: This Mac

    @Test(.tags(.hardware), .enabled(if: !skipHardware)) func theCoresOfThisMac() throws {
        let chip = CPUTopology.current()
        let count = try HostCPU.perCoreTicks().count
        #expect(chip.groups.flatMap(\.cores).sorted() == Array(0..<count))
        // The registry has a letter for each core.
        #expect(CPUTopology.clusterTypes().count == count)
    }
}
