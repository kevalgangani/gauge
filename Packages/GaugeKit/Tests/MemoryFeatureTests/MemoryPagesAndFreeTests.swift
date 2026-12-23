import Foundation
import GaugeCore
import GaugeUI
import SystemKit
import Testing

@testable import MemoryFeature

@Suite @MainActor final class MemoryPagesAndFreeTests {
    private let gib: UInt64 = 1 << 30
    private var suiteNames: [String] = []

    isolated deinit {
        for name in suiteNames { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    private func preferences(_ test: String = #function) throws -> MemoryPreferences {
        let (defaults, name) = try testDefaults(test)
        suiteNames.append(name)
        return MemoryPreferences(defaults: defaults)
    }

    // MARK: - Used and free

    @Test func freeIsWhatUsedLeaves() {
        let usage = memoryUsage(from: fixtureStatistics(), physicalBytes: fixturePhysicalBytes)
        #expect(usage.usedBytes == 7 * gib)
        #expect(usage.freeBytes == 9 * gib)
    }

    @Test func inactiveAppMemoryCanCountAsFree() {
        // App 4 GiB, of which 2 GiB (131 072 pages) is active.
        let stats = fixtureStatistics(activePages: 131_072, inactivePages: 200_000)
        let usual = memoryUsage(from: stats, physicalBytes: fixturePhysicalBytes)
        #expect(usual.usedBytes == 7 * gib)
        let lenient = memoryUsage(from: stats, physicalBytes: fixturePhysicalBytes, countsInactiveAsFree: true)
        #expect(lenient.usedBytes == 5 * gib)
        #expect(lenient.freeBytes == 11 * gib)
        #expect(lenient.usedFraction == 5.0 / 16)
        // The breakdown still shows all app memory.
        #expect(lenient.appBytes == 4 * gib)
    }

    // MARK: - Page rates

    @Test func pageRatesArePerSecondBetweenSamples() async {
        let model = MemoryModel(
            reader: FakeMemoryReader([
                .success(memorySnapshot(pageins: 100, pageouts: 5, at: 0)),
                .success(memorySnapshot(pageins: 160, pageouts: 5, at: 2)),
            ]))
        await model.sample()
        #expect(model.pageRates == nil)
        await model.sample()
        #expect(model.pageRates == PageRates(pageInsPerSecond: 30, pageOutsPerSecond: 0))
    }

    /// macOS counts memory written to the swap file apart from other page-outs.
    @Test func swappingOutCountsAsPagingOut() async {
        let model = MemoryModel(
            reader: FakeMemoryReader([
                .success(memorySnapshot(pageouts: 5, swapouts: 100, at: 0)),
                .success(memorySnapshot(pageouts: 9, swapouts: 160, at: 2)),
            ]))
        await model.sample()
        await model.sample()
        #expect(model.pageRates == PageRates(pageInsPerSecond: 0, pageOutsPerSecond: 32))
    }

    @Test func resetDropsThePageBaseline() async {
        let model = MemoryModel(
            reader: FakeMemoryReader([
                .success(memorySnapshot(pageins: 100, at: 0)), .success(memorySnapshot(pageins: 900, at: 2)),
            ]))
        await model.sample()
        model.reset()
        await model.sample()
        #expect(model.pageRates == nil)
    }

    // MARK: - Menu bar items

    @Test func newItemsAreOffByDefault() {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([]))
        #expect(monitor.menuBarItems.map(\.id) == ["memory", "memory.pages", "memory.usedFree"])
        #expect(monitor.menuBarItems.dropFirst().allSatisfy { !$0.defaultEnabled })
        #expect(monitor.menuBarItems[1].supportedStyles == [.value])
    }

    @Test(arguments: [
        (UInt64(10), UInt64(0), true, false, "Paging in, not paging out"),
        (0, 10, false, true, "Paging out, not paging in"),
        (10, 10, true, true, "Paging in and out"),
        (0, 0, false, false, "Not paging"),
    ])
    func pageActivityFillsADotPerDirection(
        pageins: UInt64, pageouts: UInt64, pagingIn: Bool, pagingOut: Bool, spoken: String
    ) async {
        let model = MemoryModel(
            reader: FakeMemoryReader([
                .success(memorySnapshot(at: 0)), .success(memorySnapshot(pageins: pageins, pageouts: pageouts, at: 1)),
            ]))
        #expect(MemoryMonitor.pagesReading(model).valueText == nil)
        await model.sample()
        await model.sample()
        let reading = MemoryMonitor.pagesReading(model)
        #expect(reading.activity == MenuBarActivity(top: pagingIn, bottom: pagingOut))
        #expect(reading.valueText == spoken)
    }

    @Test func usedFreeIsAPair() async {
        let model = MemoryModel(reader: FakeMemoryReader([.success(memorySnapshot(at: 0))]))
        await model.sample()
        let pair = MemoryMonitor.usedFreeReading(model).pair
        #expect(pair?.top.valueText == Formatters.bytes(Int64(7 * gib), style: .memory))
        #expect(pair?.bottom.valueText == Formatters.bytes(Int64(9 * gib), style: .memory))
        #expect(pair.map { String(localized: $0.top.label) } == "Used")
        #expect(pair.map { String(localized: $0.bottom.label) } == "Free")
        #expect(pair?.top.fraction == 0.4375)
    }

    /// Used and Free keeps one width: its texts reserve room for two decimals just under
    /// the Mac's memory and for "999.9 MB", not only for the whole amount ("16 GB").
    @Test func usedFreeReservesItsWidestTexts() async {
        let model = MemoryModel(reader: FakeMemoryReader([.success(memorySnapshot(at: 0))]))
        await model.sample()
        let reading = MemoryMonitor.usedFreeReading(model)
        let expected = [
            Formatters.bytes(Int64(16 * gib), style: .memory),
            Formatters.bytes(Int64(Double(16 * gib) * 0.999), style: .memory),
            Formatters.bytes(1_048_471_552, style: .memory),
        ]
        #expect(reading.pair?.reservedValueTexts == expected)
        #expect(reading.reservedValueTexts == expected)
        #expect(MemoryMonitor.reservedBytesTexts(physicalBytes: 32 * 1_073_741_824).contains("31.97 GB"))
        #expect(MemoryMonitor.reservedBytesTexts(physicalBytes: 32 * 1_073_741_824).contains("999.9 MB"))
    }

    @Test func countingInactiveAsFreeAppliesToTheNextSample() async throws {
        let preferences = try preferences()
        let monitor = MemoryMonitor(
            reader: FakeMemoryReader([.success(memorySnapshot(activePages: 131_072, at: 0))]),
            preferences: preferences)
        preferences.countsInactiveAsFree = true
        await monitor.model.sample()
        #expect(monitor.model.usage?.usedBytes == 5 * gib)
    }

    @Test func onlyTheMainItemShowsTheDropdownOptions() {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([]))
        #expect(monitor.settingsView(for: "memory") != nil)
        #expect(monitor.settingsView(for: "memory.pages") == nil)
        #expect(monitor.settingsView(for: "memory.usedFree") == nil)
    }

    // MARK: - Preferences

    @Test func optionsDefaultToTodaysBehaviourAndPersist() throws {
        let (defaults, name) = try testDefaults()
        suiteNames.append(name)
        let preferences = MemoryPreferences(defaults: defaults)
        #expect(preferences.countsInactiveAsFree == false)
        #expect(preferences.processMemory == .footprint)
        preferences.countsInactiveAsFree = true
        preferences.processMemory = .resident
        let reloaded = MemoryPreferences(defaults: defaults)
        #expect(reloaded.countsInactiveAsFree)
        #expect(reloaded.processMemory == .resident)
        defaults.set("bogus", forKey: "memory.processMemory")
        #expect(MemoryPreferences(defaults: defaults).processMemory == .footprint)
    }

    @Test func topProcessesCanRankByRealMemory() {
        let footprints = [
            ProcessMemoryFootprint(pid: 1, name: "a", bytes: 300, residentBytes: 100),
            ProcessMemoryFootprint(pid: 2, name: "b", bytes: 100, residentBytes: 400),
        ]
        #expect(topProcesses(footprints, limit: 2, by: .footprint).map(\.subject.name) == ["a", "b"])
        #expect(topProcesses(footprints, limit: 2, by: .resident).map(\.subject.name) == ["b", "a"])
        #expect(ProcessMemory.resident.bytes(of: ProcessMemoryAmount(footprint: 300, resident: 100)) == 100)
    }
}
