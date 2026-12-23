import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import DiskFeature

private let gigabyte: Int64 = 1_000_000_000

@Suite struct FreeSpaceFormatTests {
    private let en = Locale(identifier: "en_US")

    /// At most three digits, moving up a unit where the text would reach 1,000.
    @Test(
        arguments: [
            (0, "0 MB"), (-5, "0 MB"), (999_499_999, "999 MB"), (999_500_000, "1.0 GB"), (9_940_000_000, "9.9 GB"),
            (9_950_000_000, "10 GB"), (213_600_000_000, "214 GB"), (999_499_999_999, "999 GB"),
            (999_500_000_000, "1.00 TB"), (1_254_000_000_000, "1.25 TB"), (9_996_000_000_000, "10.0 TB"),
            (99_960_000_000_000, "100 TB"), (1_200_000_000_000_000, "1,200 TB"),
        ] as [(Int64, String)])
    func textKeepsThreeDigits(bytes: Int64, text: String) {
        #expect(FreeSpaceFormat.text(bytes, locale: en) == text)
    }

    @Test func reservedTextsCoverTheVolumesUnits() {
        #expect(FreeSpaceFormat.steadyWidthTexts(totalBytes: nil, locale: en) == ["999 MB", "999 GB"])
        #expect(FreeSpaceFormat.steadyWidthTexts(totalBytes: 494 * gigabyte, locale: en) == ["999 MB", "999 GB"])
        #expect(
            FreeSpaceFormat.steadyWidthTexts(totalBytes: 2_000 * gigabyte, locale: en)
                == ["999 MB", "999 GB", "9.99 TB"])
        #expect(
            FreeSpaceFormat.steadyWidthTexts(totalBytes: 16_000 * gigabyte, locale: en)
                == ["999 MB", "999 GB", "9.99 TB", "99.9 TB"])
    }
}

/// Pins what the Disk item and the volume items show as "Menu bar shows" is Used or Free Space.
@Suite @MainActor struct DiskMenuBarValueTests {
    /// 494 GB with 214 GB free, 100 GB of it purgeable.
    private let disk = volume(
        "Macintosh HD", id: "/", startup: true, total: 494 * gigabyte, free: 214 * gigabyte, uuid: "U-0",
        purgeable: 100 * gigabyte)

    @Test func freeSpaceReplacesOnlyTheText() {
        let used = DiskMonitor.reading(of: disk, history: [0.5], shows: .used)
        var free = DiskMonitor.reading(of: disk, history: [0.5], shows: .free)
        #expect(used.valueText == Formatters.percent(280.0 / 494))
        #expect(free.valueText == FreeSpaceFormat.text(214 * gigabyte))
        #expect(
            MenuBarLabel.accessibilityValueText(for: free) == "\(FreeSpaceFormat.text(214 * gigabyte)) free")
        free.valueText = used.valueText
        free.spokenValue = nil
        free.reservedValueTexts = used.reservedValueTexts
        #expect(free == used)
    }

    @Test func anUnknownVolumeOrTotalShowsNoValue() {
        #expect(DiskMonitor.reading(of: nil, history: [], shows: .free).valueText == nil)
        let unknown = volume("Share", kind: .network, total: 0, free: 0)
        #expect(DiskMonitor.reading(of: unknown, history: [], shows: .free).valueText == nil)
    }

    /// The Disk item follows both options at once, without being rebuilt.
    @Test func theItemFollowsTheOptionAndPurgeableSpace() async throws {
        let m = try diskMonitor(reader: FakeDiskReader(startup: [.success(volumes([disk], at: 0))]))
        await m.model.sample()
        let item = try #require(m.menuBarItems.first)
        #expect(item.reading().valueText == Formatters.percent(280.0 / 494))
        m.preferences.menuBarValue = .free
        #expect(item.reading().valueText == FreeSpaceFormat.text(214 * gigabyte))
        m.preferences.countsPurgeableAsFree = false
        #expect(item.reading().valueText == FreeSpaceFormat.text(114 * gigabyte))
        #expect(item.reading().warningValue == 380.0 / 494)
    }

    @Test func volumeItemsFollowItToo() async throws {
        let backup = volume(
            "Backup", kind: .external, total: 2_000 * gigabyte, free: 1_250 * gigabyte, uuid: "U-1",
            purgeable: 250 * gigabyte)
        let m = try diskMonitor(reader: FakeDiskReader(volumes: [.success(volumes([disk, backup], at: 0))]))
        m.choices.remember([backup])
        m.choices.setChosen(true, "U-1")
        await m.model.sample()
        let item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        m.preferences.menuBarValue = .free
        #expect(item.reading().valueText == FreeSpaceFormat.text(1_250 * gigabyte))
        m.preferences.countsPurgeableAsFree = false
        #expect(item.reading().valueText == FreeSpaceFormat.text(1_000 * gigabyte))
    }

    /// The item is as wide with any amount of space left.
    @Test(arguments: [494, 2_000, 16_000] as [Int64], [MenuBarStyle.value, .labelValue])
    func theWidthStaysSteady(total: Int64, style: MenuBarStyle) {
        var widths: Set<CGFloat> = []
        for free in [0, 5, 95, 214, 494, 1_250, 9_800, 15_200] as [Int64] where free <= total {
            let bytes = free == 0 ? 750_000_000 : free * gigabyte
            let reading = DiskMonitor.reading(
                of: volume("Disk", total: total * gigabyte, free: bytes), history: [], shows: .free)
            let item = MenuBarItem(
                id: "disk", title: "Disk", caption: "Disk", symbolName: DiskMonitor.symbolName, tint: .gray,
                defaultEnabled: false, reading: { reading })
            let options = MenuBarOptions(style: style, showValue: true, warningEnabled: false, warningThreshold: 0)
            let label = MenuBarLabel(item: item, reading: reading, options: options)
            widths.insert(NSHostingView(rootView: label).fittingSize.width)
        }
        #expect(widths.count == 1)
    }

    @Test func theOptionIsStoredAndDefaultsToUsed() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = DiskPreferences(defaults: defaults)
        #expect(preferences.menuBarValue == .used)
        preferences.menuBarValue = .free
        #expect(defaults.string(forKey: "disk.menuBarValue") == "free")
        #expect(DiskPreferences(defaults: defaults).menuBarValue == .free)
        defaults.set("bogus", forKey: "disk.menuBarValue")
        #expect(DiskPreferences(defaults: defaults).menuBarValue == .used)
    }
}
