import GaugeCore
import GaugeUI
import SwiftUI

extension DiskMonitor {
    /// The Read and Write item's id.
    static let activityItemID = "disk.activity"
    /// The Disk Activity item's id.
    static let activityDotsItemID = "disk.activityDots"

    /// The widest rates the Read and Write item reserves room for, so it doesn't jitter.
    static let reservedRateTexts = [
        Formatters.bytesPerSecond(999_000), Formatters.bytesPerSecond(99_900_000),
        Formatters.bytesPerSecond(9_990_000_000),
    ]

    /// Read and Write (off by default): the read rate over the write rate, like Network's
    /// download over upload.
    var activityItem: MenuBarItem {
        MenuBarItem(
            id: Self.activityItemID, title: Self.resource("Read and Write"), caption: Self.displayName,
            summary: Self.resource("The read rate over the write rate, on two lines."),
            symbolName: "gauge.disk.activity", tint: .gray, defaultEnabled: false,
            supportedStyles: [.value, .labelValue], styleNames: [.value: Self.resource("Speed")],
            sameDrawing: [.labelValue: .value],
            reading: { [model] in Self.activityReading(model) })
    }

    /// Disk Activity (off by default): two dots, the top filled while the disk is read, the
    /// bottom while it is written.
    var activityDotsItem: MenuBarItem {
        MenuBarItem(
            id: Self.activityDotsItemID, title: Self.resource("Disk Activity"), caption: Self.displayName,
            summary: Self.resource("Two dots: the top fills while the disk is read, the bottom while it is written."),
            symbolName: "gauge.disk.activity", tint: .gray, defaultEnabled: false, supportedStyles: [.value],
            presentedUnder: Self.activityItemID, styleNames: [.value: Self.resource("Activity Dots")],
            reading: { [model] in Self.activityDotsReading(model) })
    }

    /// The Read and Write reading: read over write, each also as a fraction of the menu
    /// bar graph's peak for the meters, and the busier of the two as the value and history.
    static func activityReading(_ model: DiskModel) -> MenuBarReading {
        let rates = model.displayedRates
        let history = MenuBarReading.recent(model.rateHistory.elements)
        let peak = DiskActivityTile.peak(history)
        func half(_ symbol: String, _ label: String.LocalizationValue, _ rate: Double?) -> MenuBarPair.Half {
            MenuBarPair.Half(
                symbol: symbol, label: resource(label), valueText: rate.map { Formatters.bytesPerSecond($0) },
                fraction: rate.map { min($0 / peak, 1) })
        }
        let pair = MenuBarPair(
            top: half("arrow.down.doc", "Read", rates?.readBytesPerSecond),
            bottom: half("arrow.up.doc", "Write", rates?.writeBytesPerSecond), reservedValueTexts: reservedRateTexts)
        let busiest = rates.map { max($0.readBytesPerSecond, $0.writeBytesPerSecond) }
        return MenuBarReading(
            valueText: busiest.map { Formatters.bytesPerSecond($0) }, fraction: busiest.map { min($0 / peak, 1) },
            history: history.map { max($0.readBytesPerSecond, $0.writeBytesPerSecond) }, historyRange: 0...peak,
            warningValue: nil, pair: pair, reservedValueTexts: reservedRateTexts)
    }

    /// The Disk Activity reading: the top dot filled while bytes were read during the last
    /// interval, the bottom one while bytes were written. The value text is what VoiceOver
    /// reads, for example "Reading, not writing".
    static func activityDotsReading(_ model: DiskModel) -> MenuBarReading {
        let activity = model.displayedRates.map {
            MenuBarActivity(top: $0.readBytesPerSecond > 0, bottom: $0.writeBytesPerSecond > 0)
        }
        return MenuBarReading(
            valueText: activity.map(spokenActivity), fraction: nil, warningValue: nil,
            activity: activity ?? MenuBarActivity(top: false, bottom: false))
    }

    /// What VoiceOver reads for disk `activity`.
    static func spokenActivity(_ activity: MenuBarActivity) -> String {
        switch (activity.top, activity.bottom) {
        case (true, true): String(localized: "Reading and writing", bundle: .module)
        case (true, false): String(localized: "Reading, not writing", bundle: .module)
        case (false, true): String(localized: "Writing, not reading", bundle: .module)
        case (false, false): String(localized: "Not reading or writing", bundle: .module)
        }
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .diskFeature)
    }
}
