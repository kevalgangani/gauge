import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import DiskFeature

/// Pins the drawn Disk dropdown: its sections and what each says, read as VoiceOver reads it.
@Suite(.serialized) @MainActor struct DiskDropdownTests {
    private static let titles = [
        "Activity", "Disks", "Network disks", "Removable disks", "Not mounted",
    ]

    private func titles(in spoken: [String]) -> [String] { spoken.filter(Self.titles.contains) }

    private func row(_ name: String, in spoken: [String]) -> String? {
        spoken.first { $0.hasPrefix("\(name), ") }
    }

    @Test func theSectionsAreListedUnderTheirSavedIDs() {
        #expect(
            DiskDropdown.sections.map(\.id) == [
                "overview", "activity", "volumes", "networkDisks", "removable", "notMounted", "apps",
            ])
        #expect(
            DiskDropdown.sections.map { String(localized: $0.title) } == [
                "Overview", "Activity", "Disks", "Network disks", "Removable disks", "Not mounted", "App shortcuts",
            ])
        #expect(DiskDropdown.sections.filter { !$0.isShownByDefault }.map(\.id) == ["notMounted"])
    }

    @Test func theOverviewShowsTheRingFreeSpaceAndRates() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        let spoken = try await fixture.spoken()
        #expect(spoken.contains("Disk used, \(Formatters.percent(boardStartup.usedFraction!))"), "\(spoken)")
        let free = Formatters.bytes(382_300_000_000)
        #expect(spoken.contains("Free of \(Formatters.bytes(994_700_000_000)), \(free)"), "\(spoken)")
        #expect(spoken.contains("Read, \(Formatters.bytesPerSecond(1_800_000))"), "\(spoken)")
        #expect(spoken.contains("Write, \(Formatters.bytesPerSecond(344_000))"), "\(spoken)")
    }

    /// The board's one "Disks" group: the share is listed with the disks, each row saying its kind.
    @Test func disksSharesAndExternalDisksMakeOneGroup() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        let spoken = try await fixture.spoken()
        #expect(titles(in: spoken) == ["Activity", "Disks"], "\(spoken)")
        let startup = try #require(row("Macintosh HD", in: spoken))
        #expect(startup.contains("\(Formatters.bytes(382_300_000_000)) free"), "\(startup)")
        #expect(startup.contains("Internal"), "\(startup)")
        let used = Formatters.bytes(612_400_000_000)
        #expect(startup.contains("\(used) of \(Formatters.bytes(994_700_000_000)) used"), "\(startup)")
        #expect(try #require(row("Backup", in: spoken)).contains("External"))
        #expect(try #require(row("Studio NAS", in: spoken)).contains("Network"))
    }

    @Test func removableMediaSaysSoInItsRow() async throws {
        let stick = volume("Stick", kind: .external, total: 100, free: 50, removable: true)
        let fixture = DiskFixture([boardStartup, stick])
        await fixture.read()
        #expect(try #require(row("Stick", in: try await fixture.spoken())).contains("Removable"))
    }

    /// A section moved away from the disks keeps its own title.
    @Test func aSectionOnItsOwnKeepsItsTitle() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        fixture.customization.setOrder([
            "overview", "networkDisks", "activity", "volumes", "removable", "notMounted", "apps",
        ])
        let spoken = try await fixture.spoken()
        #expect(titles(in: spoken) == ["Network disks", "Activity", "Disks"], "\(spoken)")
    }

    @Test func theSavedLayoutIsReadUnderItsKeys() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        fixture.store.defaults.set(
            ["notMounted", "volumes", "overview", "activity", "networkDisks", "removable", "apps"],
            forKey: "dropdown.disk.sections")
        fixture.store.defaults.set(["activity"], forKey: "dropdown.disk.hidden")
        fixture.store.defaults.set(true, forKey: "disk.showNotMounted")
        fixture.store.defaults.set(false, forKey: "disk.showNetwork")
        fixture.customization.reload()
        let spoken = try await fixture.spoken()
        #expect(titles(in: spoken) == ["Not mounted", "Disks"], "\(spoken)")
        #expect(row("Studio NAS", in: spoken) == nil, "\(spoken)")
        #expect(spoken.contains("Archive, \(Formatters.bytes(500_000_000_000))"), "\(spoken)")
    }

    @Test func removableDisksCanBeHidden() async throws {
        let stick = volume("Stick", kind: .external, total: 100, free: 50, removable: true)
        let fixture = DiskFixture([boardStartup, stick])
        await fixture.read()
        fixture.store.defaults.set(false, forKey: "disk.showRemovable")
        fixture.customization.reload()
        #expect(row("Stick", in: try await fixture.spoken()) == nil)
    }

    @Test func withoutOtherDisksThereIsOnlyTheStartupDisk() async throws {
        let fixture = DiskFixture([boardStartup], unmounted: [])
        await fixture.read()
        fixture.customization.setShown(true, sectionID: "notMounted")
        let spoken = try await fixture.spoken()
        #expect(titles(in: spoken) == ["Activity", "Disks"], "\(spoken)")
        #expect(!spoken.contains { $0.hasPrefix("Eject") })
    }

    @Test func aCombinedSummaryIsTheOverviewAlone() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        let spoken = try await fixture.spoken(fixture.monitor.combinedSummary)
        #expect(titles(in: spoken).isEmpty, "\(spoken)")
        #expect(spoken.contains { $0.hasPrefix("Free of") }, "\(spoken)")
    }

    @Test func beforeTheFirstReadingItIsLoading() async throws {
        let fixture = DiskFixture()
        let spoken = try await fixture.spoken()
        #expect(spoken.contains("Read, Loading"), "\(spoken)")
        #expect(spoken.contains("Disk used, Loading"), "\(spoken)")
    }

    @Test func theGraphHasPeaksAndTakesAStoredRange() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        let spoken = try await fixture.spoken()
        #expect(spoken.contains("Read, peak \(Formatters.bytesPerSecond(1_800_000))"), "\(spoken)")
        #expect(spoken.contains { $0.hasPrefix("Time range") && $0.contains("Last 10 min") }, "\(spoken)")

        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: "disk")
        let source = DropdownHistorySource(
            feature: "disk", charts: fixture.monitor.historyCharts, selection: selection,
            load: { _, _ in .off }, openWindow: {}, openSettings: {})
        let stored = try await fixture.spoken(fixture.monitor.detailView.environment(\.historySource, source))
        #expect(stored.contains { $0.contains("last 24 hours") }, "\(stored)")
    }

    /// The current rates are in the overview. Without it, the legend says them.
    @Test func withoutTheOverviewTheGraphSaysTheCurrentRates() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        fixture.customization.setShown(false, sectionID: "overview")
        let rate = Formatters.bytesPerSecond(1_800_000)
        let spoken = try await fixture.spoken()
        #expect(spoken.contains("Read, \(rate), peak \(rate)"), "\(spoken)")
    }

    @Test func activityPerDiskNamesEachDrivesVolumes() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        #expect(!(try await fixture.spoken()).contains { $0.hasPrefix("Backup, Read ") })
        let second = DiskFixture()
        second.monitor.preferences.activityMode = .perDisk
        await second.read()
        let read = Formatters.bytesPerSecond(200_000)
        let spoken = try await second.spoken()
        #expect(spoken.contains("Backup, Read \(read), write \(Formatters.bytesPerSecond(0))"), "\(spoken)")
    }

    private func isRed(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> Bool {
        red > 0.85 && green < 0.35 && blue < 0.35
    }

    @Test(arguments: [(93, true), (90, true), (89, false)])
    func theBarIsRedFromNinetyPercent(percent: Int, isDrawnRed: Bool) async throws {
        let full = volume("Full", kind: .external, total: 100, free: Int64(100 - percent))
        let fixture = DiskFixture([startup(used: 0.5), full])
        await fixture.read()
        #expect((pixels(of: fixture.monitor.detailView, matching: isRed) > 100) == isDrawnRed)
    }

    @Test(arguments: [("used", "volumes"), ("used", "overview"), ("read", "activity"), ("write", "activity")])
    func everyColourIsTheUsersChoice(well: String, section: String) async throws {
        let fixture = DiskFixture()
        await fixture.read()
        for other in DiskDropdown.sections.map(\.id) where other != section {
            fixture.customization.setShown(false, sectionID: other)
        }
        func magenta(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> Bool {
            red > 0.9 && green < 0.15 && blue > 0.9
        }
        #expect(pixels(of: fixture.monitor.detailView, matching: magenta) == 0)
        fixture.customization.setColor(RGBAColor(red: 1, green: 0, blue: 1), wellID: well)
        #expect(pixels(of: fixture.monitor.detailView, matching: magenta) > 10)
    }

    @Test func pictures() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        fixture.customization.setShown(true, sectionID: "notMounted")
        try ViewRenderer.write(
            fixture.monitor.detailView.background(Color(nsColor: .windowBackgroundColor)), named: "Disk", width: 320)
    }
}

/// The rates beside a drive change every two seconds; nothing may move with their digits.
@Suite @MainActor struct DiskDriveRowTests {
    private func dots(read: String, write: String) throws -> [Int] {
        let magenta = Color(red: 1, green: 0, blue: 1)
        let row = DiskDriveRow(label: "Backup", read: read, write: write, readColor: magenta, writeColor: magenta)
            .frame(width: 292)
            .background(Color.white)
        let image = try #require(ViewRenderer.image(of: row, width: 292, isDark: false))
        return (0..<image.pixelsWide).filter { x in
            (0..<image.pixelsHigh).contains { y in
                guard let color = image.pixelColor(x: x, y: y) else { return false }
                return color.redComponent > 0.9 && color.greenComponent < 0.15 && color.blueComponent > 0.9
            }
        }
    }

    @Test func theDotsStayPutWhateverTheRates() throws {
        let short = try dots(read: "0 kB/s", write: "1 kB/s")
        #expect(!short.isEmpty)
        #expect(try dots(read: "999 MB/s", write: "99.9 MB/s") == short)
    }
}
