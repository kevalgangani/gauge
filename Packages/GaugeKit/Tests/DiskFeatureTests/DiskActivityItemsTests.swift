import Foundation
import GaugeCore
import GaugeUI
import SystemKit
import Testing

@testable import DiskFeature

@Suite @MainActor struct DiskActivityItemsTests {
    private let idle = [drive(1, read: 0, written: 0)]

    @Test func readAndWriteItemIsAPairOffByDefault() async throws {
        let reader = FakeDiskReader(activity: [
            .success(activity(idle, at: 0)), .success(activity([drive(1, read: 4_000_000, written: 0)], at: 2)),
        ])
        let m = try diskMonitor(reader: reader)
        let item = try #require(m.menuBarItems.first { $0.id == "disk.activity" })
        #expect(!item.defaultEnabled && item.supportedStyles == [.value, .labelValue])
        #expect(String(localized: item.title) == "Read and Write")
        let empty = item.reading()
        #expect(empty.valueText == nil && empty.pair?.top.valueText == nil)
        await m.model.sample()
        await m.model.sample()
        let reading = item.reading()
        let pair = try #require(reading.pair)
        #expect(pair.top.symbol == "arrow.down.doc" && pair.bottom.symbol == "arrow.up.doc")
        #expect(String(localized: pair.top.label) == "Read" && String(localized: pair.bottom.label) == "Write")
        #expect(pair.top.valueText == Formatters.bytesPerSecond(2_000_000))
        #expect(pair.bottom.valueText == Formatters.bytesPerSecond(0))
        #expect(pair.reservedValueTexts == DiskMonitor.reservedRateTexts)
        #expect(reading.valueText == Formatters.bytesPerSecond(2_000_000))
        #expect(reading.history == [2_000_000])
    }

    /// The live buffers keep 600 samples for the dropdown; the menu bar draws the last 300, on a
    /// scale of those alone.
    @Test func theMenuBarDrawsTheLast300OfTheLiveSamples() async {
        var read: UInt64 = 0
        // The first sample is only a baseline. The burst is in the buffer but not in the menu bar.
        let reads = (0...700).map { second -> Result<DiskActivitySnapshot, any Error> in
            read += second == 250 ? 50_000_000 : 1_000
            return .success(activity([drive(1, read: read, written: 0)], at: second))
        }
        let backup = volume("Backup", uuid: "U-1")
        let model = DiskModel(
            reader: FakeDiskReader(activity: reads, volumes: [.success(volumes([startup(), backup], at: 0))]),
            now: { origin })
        model.trackedVolumeIDs = ["U-1"]
        for _ in reads { await model.sample() }
        #expect(model.rateHistory.count == 600 && model.usedHistory.count == 600)
        #expect(model.volumeHistory(uuid: "U-1").count == 600)
        #expect(DiskMonitor.menuBarReading(model).history.count == 300)
        #expect(DiskMonitor.volumeReading(model, uuid: "U-1").history.count == 300)
        let rates = DiskMonitor.activityReading(model)
        #expect(rates.history == Array(repeating: 1_000, count: 300))
        #expect(rates.historyRange == 0...DiskActivityTile.peakFloor)
    }

    @Test func activityDotsShowReadingAndWriting() async throws {
        let reader = FakeDiskReader(activity: [
            .success(activity(idle, at: 0)), .success(activity([drive(1, read: 0, written: 4_096)], at: 1)),
        ])
        let m = try diskMonitor(reader: reader)
        let item = try #require(m.menuBarItems.first { $0.id == "disk.activityDots" })
        #expect(!item.defaultEnabled && item.supportedStyles == [.value])
        #expect(String(localized: item.title) == "Disk Activity")
        #expect(item.reading().activity == MenuBarActivity(top: false, bottom: false))
        #expect(item.reading().valueText == nil)
        await m.model.sample()
        await m.model.sample()
        #expect(item.reading().activity == MenuBarActivity(top: false, bottom: true))
        #expect(item.reading().valueText == "Writing, not reading")
    }

    @Test func spokenActivityCoversEveryCase() {
        #expect(DiskMonitor.spokenActivity(MenuBarActivity(top: true, bottom: true)) == "Reading and writing")
        #expect(DiskMonitor.spokenActivity(MenuBarActivity(top: true, bottom: false)) == "Reading, not writing")
        #expect(DiskMonitor.spokenActivity(MenuBarActivity(top: false, bottom: true)) == "Writing, not reading")
        #expect(DiskMonitor.spokenActivity(MenuBarActivity(top: false, bottom: false)) == "Not reading or writing")
    }
}
