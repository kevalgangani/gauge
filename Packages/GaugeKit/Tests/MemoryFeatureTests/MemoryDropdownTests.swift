import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import MemoryFeature

/// Pins the drawn Memory dropdown: its sections and what each says, read as VoiceOver reads it.
///
/// The fixture Mac has 16 GiB with App 4, Wired 2 and Compressed 1 GiB, so 7 used and 9 free.
@Suite(.serialized) @MainActor struct MemoryDropdownTests {
    let store = TestDefaults()
    let settings: SettingsStore

    init() {
        settings = SettingsStore(defaults: store.defaults)
    }

    private let footprints = [
        ProcessMemoryFootprint(pid: 1, name: "Alpha", bytes: 3 << 30),
        ProcessMemoryFootprint(pid: 2, name: "Beta", bytes: 2 << 30),
    ]

    func monitor(pressure: MemoryPressure = .normal, activePages: UInt64 = 0) async -> MemoryMonitor {
        let reader = FakeMemoryReader(
            (0..<8).map {
                .success(
                    memorySnapshot(
                        pressure: pressure, processes: footprints, activePages: activePages,
                        pageins: UInt64($0) * 60, at: $0 * 2))
            })
        let monitor = MemoryMonitor(
            reader: reader, preferences: MemoryPreferences(defaults: store.defaults), settings: settings)
        monitor.detailDidOpen()
        await monitor.model.sample()
        await monitor.model.sample()
        return monitor
    }

    func spoken(_ view: some View) async throws -> [String] {
        try await HostedView(view).elements().map(\.spoken).filter { !$0.isEmpty }
    }

    func bytes(_ gibibytes: UInt64) -> String {
        Formatters.bytes(Int64(gibibytes << 30), style: .memory)
    }

    private static let titles = ["Usage history", "Breakdown", "Pages", "Top processes"]

    private func titles(in spoken: [String]) -> [String] {
        spoken.filter(Self.titles.contains)
    }

    /// Usage history hidden and Top processes set to None: nothing is left to open its Combined block for.
    @Test func withoutItsGraphAndProcessesItsBlockDoesNotOpen() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        monitor.dropdownCustomization?.setShown(false, sectionID: "pressure")
        #expect(try await spoken(#require(monitor.combinedDetail)).first?.hasPrefix("Alpha") == true)
        let preferences = MemoryPreferences(defaults: store.defaults)
        preferences.processes.topProcessCount = 0
        let withNone = MemoryMonitor(reader: FakeMemoryReader([]), preferences: preferences, settings: settings)
        #expect(withNone.combinedDetail == nil)
    }

    /// The breakdown, which says it in the dropdown, isn't in the block. The numbers are those of 1.7.0's.
    @Test(arguments: [true, false])
    func anOpenBlockSaysWhatItsColoursAre(showsBreakdown: Bool) async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        monitor.dropdownCustomization?.setShown(showsBreakdown, sectionID: "breakdown")
        let block = try await spoken(#require(monitor.combinedDetail))
        let shares = try #require(monitor.model.displayedUsage.flatMap(MemoryShares.init))
        let parts = [
            ("App", shares.app), ("Wired", shares.wired), ("Compressed", shares.compressed), ("Free", shares.free),
        ]
        let legend = parts.map { "\($0), \(Formatters.percent(Double($1) / 100))" }
        #expect(block.filter(legend.contains) == legend, "\(block)")
    }

    @Test func theSectionsAreListedUnderTheirSavedIDs() {
        let ids = MemoryDropdown.sections.map(\.id)
        #expect(ids == ["overview", "pressure", "breakdown", "pages", "processes", "apps"])
        #expect(
            MemoryDropdown.sections.map { String(localized: $0.title) }
                == ["Overview", "Usage history", "Breakdown", "Pages", "Top processes", "App shortcuts"])
    }

    @Test func theSectionsAreDrawnInOrder() async throws {
        defer { store.cleanUp() }
        let spoken = try await spoken(await monitor().detailView)
        #expect(titles(in: spoken) == Self.titles)
    }

    @Test func theOverviewShowsTheRingAndUsedPressureAndSwap() async throws {
        defer { store.cleanUp() }
        let spoken = try await spoken(await monitor().detailView)
        #expect(spoken.contains("Memory used, \(Formatters.percent(0.4375))"))
        #expect(spoken.contains("Used of \(bytes(16)), \(bytes(7))"))
        #expect(spoken.contains("Pressure, Normal"))
        #expect(spoken.contains("Swap used, \(bytes(1))"))
    }

    @Test func highPressureIsSaidInWords() async throws {
        defer { store.cleanUp() }
        let spoken = try await spoken(await monitor(pressure: .critical).detailView)
        #expect(spoken.contains("Pressure, Critical"))
    }

    @Test func theBreakdownListsEachPartAndFree() async throws {
        defer { store.cleanUp() }
        let spoken = try await spoken(await monitor().detailView)
        for row in ["App, \(bytes(4))", "Wired, \(bytes(2))", "Compressed, \(bytes(1))", "Free, \(bytes(9))"] {
            #expect(spoken.contains(row), "\(row) in \(spoken)")
        }
    }

    /// With inactive memory counted as free only the active part of App is used, and the rows still add up.
    @Test func inactiveMemoryCountedAsFreeMovesFromAppToFree() async throws {
        defer { store.cleanUp() }
        store.defaults.set(true, forKey: "memory.inactiveIsFree")
        let spoken = try await spoken(await monitor(activePages: 131_072).detailView)
        #expect(spoken.contains("App, \(bytes(2))"))
        #expect(spoken.contains("Free, \(bytes(11))"))
    }

    @Test func pagesShowBothRates() async throws {
        defer { store.cleanUp() }
        let spoken = try await spoken(await monitor().detailView)
        #expect(spoken.contains("Page-ins, 30/s"), "\(spoken)")
        #expect(spoken.contains("Page-outs, 0/s"), "\(spoken)")
    }

    @Test func theGraphOffersItsTimeRange() async throws {
        defer { store.cleanUp() }
        let spoken = try await spoken(await monitor().detailView)
        #expect(spoken.contains { $0.hasPrefix("Time range") && $0.contains("Last 10 min") }, "\(spoken)")
        #expect(spoken.contains { $0.hasPrefix("Memory history") }, "\(spoken)")
    }

    /// Always the footprint, as Activity Monitor's Memory column shows; a saved "Real memory" is
    /// no longer read.
    @Test func processesShowTheirFootprint() async throws {
        defer { store.cleanUp() }
        store.defaults.set("resident", forKey: "memory.processMemory")
        let spoken = try await spoken(await monitor().detailView)
        let alpha = try #require(spoken.first { $0.contains("Alpha") })
        #expect(alpha.contains(bytes(3)), "\(spoken)")
        #expect(spoken.contains("Processes of other users and the system aren't shown."))
        #expect(!spoken.contains { $0.contains("Real Memory") })
    }

    @Test func noProcessesMeansNoProcessSection() async throws {
        defer { store.cleanUp() }
        store.defaults.set(0, forKey: "memory.topProcessCount")
        let spoken = try await spoken(await monitor().detailView)
        #expect(titles(in: spoken) == ["Usage history", "Breakdown", "Pages"])
    }

    @Test func theSavedOrderAndHiddenSectionsAreFollowed() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let customization = try #require(monitor.dropdownCustomization)
        customization.setOrder(["pages", "overview", "pressure", "breakdown", "processes", "apps"])
        customization.setShown(false, sectionID: "breakdown")
        let spoken = try await spoken(monitor.detailView)
        #expect(titles(in: spoken) == ["Pages", "Usage history", "Top processes"])
    }

    @Test func aCombinedSummaryIsTheOverviewAlone() async throws {
        defer { store.cleanUp() }
        let spoken = try await spoken(await monitor().combinedSummary)
        #expect(spoken.contains("Used of \(bytes(16)), \(bytes(7))"))
        #expect(titles(in: spoken).isEmpty, "\(spoken)")
    }

    @Test func beforeTheFirstReadingItIsLoadingNotEmpty() async throws {
        defer { store.cleanUp() }
        let monitor = MemoryMonitor(
            reader: FakeMemoryReader([]), preferences: MemoryPreferences(defaults: store.defaults), settings: settings)
        let spoken = try await spoken(monitor.detailView)
        #expect(spoken.contains("Pressure, Loading"), "\(spoken)")
        #expect(spoken.contains("Swap used, Loading"), "\(spoken)")
    }

    /// Whether the drawn dropdown has any pixel of pure green, which no default colour is.
    private func drawsGreen(_ monitor: MemoryMonitor) throws -> Bool {
        let image = try #require(ViewRenderer.image(of: monitor.detailView, width: 320, isDark: false))
        return (0..<image.pixelsWide).contains { x in
            (0..<image.pixelsHigh).contains { y in
                guard let color = image.pixelColor(x: x, y: y), color.alphaComponent > 0.9 else { return false }
                return color.greenComponent > 0.95 && color.redComponent < 0.1 && color.blueComponent < 0.1
            }
        }
    }

    @Test(arguments: ["overview", "pressure", "breakdown"])
    func theRingTheGraphAndTheBreakdownTakeTheUsersColour(section: String) async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let customization = try #require(monitor.dropdownCustomization)
        for other in MemoryDropdown.sections.map(\.id) where other != section {
            customization.setShown(false, sectionID: other)
        }
        #expect(!(try drawsGreen(monitor)))
        customization.setColor(RGBAColor(red: 0, green: 1, blue: 0), wellID: "app")
        #expect(try drawsGreen(monitor))
    }

    @Test func aFailedReadingSaysNoData() async throws {
        defer { store.cleanUp() }
        let monitor = MemoryMonitor(
            reader: FakeMemoryReader([]), preferences: MemoryPreferences(defaults: store.defaults), settings: settings)
        await monitor.model.sample()
        let spoken = try await spoken(monitor.detailView)
        #expect(spoken.contains("Memory used, No data"), "\(spoken)")
        #expect(spoken.contains("Page-ins, No data"), "\(spoken)")
    }

    @Test func pictures() async throws {
        defer { store.cleanUp() }
        try ViewRenderer.write(
            await monitor().detailView.background(Color(nsColor: .windowBackgroundColor)), named: "Memory", width: 320)
    }
}
