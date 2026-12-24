import Foundation
import GaugeCore
import GaugeUI
import Observation

/// The batteries of connected Bluetooth devices, and which devices the user chose to show.
///
/// Accessory levels are read on every refresh; the Bluetooth report, which costs a child
/// process, at most every ``reportInterval`` unless asked for. A device is chosen when its
/// menu bar item (`battery.device.<address>`) is enabled.
@MainActor
@Observable
final class DeviceBatteryModel {
    /// How often the Bluetooth report is read at most.
    static let reportInterval: Duration = .seconds(30)
    /// The most devices remembered at once. Past it, devices that are neither connected nor
    /// chosen are forgotten, so the saved list can't grow for good.
    static let maxRemembered = 32

    /// The connected devices that report a level, sorted by name.
    private(set) var connected: [DeviceBattery] = []
    /// How many there are, in words; `nil` for none, and until ``isCounted``.
    var countText: String? {
        guard isCounted, !connected.isEmpty else { return nil }
        return String(localized: "\(connected.count) devices", bundle: .module)
    }
    /// ``countText`` for a line in another module's dropdown. Until ``isCounted`` it is empty, a value that
    /// is loading, if there were devices the last time: a line that only came with the count would push
    /// everything below it down each time the dropdown opens.
    var lineText: String? { isCounted || !hadDevices ? countText : "" }
    /// Whether the first report since the start is in. Some devices are known before it, others only with it.
    private var isCounted = false
    /// Whether there were devices the last time they were counted.
    private var hadDevices = false
    /// Called when a device connects or goes away, or the shared warning changes; not when a
    /// level changes.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let reader: any DeviceBatteryReading
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private var report: Data?
    /// Whether the last try to read one failed.
    @ObservationIgnored private var hasReportFailed = false
    @ObservationIgnored private var reportTime: ContinuousClock.Instant?
    /// The report being read, if one is.
    @ObservationIgnored private var reportTask: Task<Void, Never>?
    /// Bumped by `settingsDidChange`, so views reading saved settings update.
    private var choiceStamp = 0

    init(
        reader: any DeviceBatteryReading, settings: SettingsStore,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.reader = reader
        self.settings = settings
        self.now = now
    }

    /// The menu bar item id of the device with `id`.
    static func itemID(_ id: String) -> String { "battery.device.\(id)" }

    /// Every remembered device, sorted by name, and by address for devices with the same name,
    /// so a list of them never moves on its own.
    var knownByName: [(id: String, device: KnownDevice)] {
        _ = choiceStamp
        return settings.knownDevices
            .map { (id: $0.key, device: $0.value) }
            .sortedByName(\.device.name, id: \.id)
    }

    /// Whether the device with `id` is shown in the menu bar.
    func isChosen(_ id: String) -> Bool {
        _ = choiceStamp
        return settings.isEnabled(itemID: Self.itemID(id), default: false)
    }

    /// Whether the user chose the device somewhere, in the menu bar or as a Combined reading,
    /// so its alert applies.
    func isWatched(_ id: String) -> Bool {
        isChosen(id)
            || (settings.isCombinedEnabled
                && settings.combinedEntries.contains { $0.templateID == Self.itemID(id) })
    }

    /// Whether the menu bar item of the device with `id` is past the limit, as far as `warnings` knows.
    func isPast(_ id: String, in warnings: WarningStates?) -> Bool {
        _ = choiceStamp
        return warnings?.isPast(warningLimit, itemID: Self.itemID(id)) == true
    }

    /// The limit every device shares.
    private var warningLimit: Double {
        settings.warningThreshold(
            itemID: DeviceMenuBarItems.warningSettingsID, rule: DeviceMenuBarItems.warningRule)
    }

    /// Whether `level` is at or below the limit every device shares, or, while it `wasLow`, not yet
    /// clearly above it; never with that warning off.
    func isLow(_ level: Double, wasLow: Bool = false) -> Bool {
        _ = choiceStamp
        let rule = DeviceMenuBarItems.warningRule
        let id = DeviceMenuBarItems.warningSettingsID
        return rule.isTriggered(
            value: level, threshold: warningLimit,
            enabled: settings.warningEnabled(itemID: id, default: rule.defaultEnabled), wasTriggered: wasLow)
    }

    /// Tells the app a device setting changed, such as the shared warning, so the menu bar
    /// redraws.
    func settingsDidChange() {
        choiceStamp += 1
        onChange?()
    }

    /// The connected device with `id`, if any.
    func device(_ id: String) -> DeviceBattery? {
        connected.first { $0.id == id }
    }

    /// Reads the levels again, and the Bluetooth report too if it is old or `forceReport`.
    ///
    /// The report runs in the background, one at a time; with `waitForReport` false (a
    /// sampler tick), the levels are updated at once and the report is applied when it
    /// arrives. The second failed report in a row drops the last good one, so devices only it
    /// reported (AirPods) go away instead of showing old levels.
    func refresh(forceReport: Bool, waitForReport: Bool = true) async {
        let isDue = reportTime.map { now() - $0 >= Self.reportInterval } ?? true
        if (forceReport || isDue) && reportTask == nil {
            reportTime = now()
            let reader = reader
            reportTask = Task { [weak self] in
                let fresh = await reader.report()
                if !Task.isCancelled { self?.apply(report: fresh) }
            }
        }
        if waitForReport, let reportTask { await reportTask.value }
        update()
    }

    /// Has the next report count the devices anew.
    func countAnew() { isCounted = false }

    /// Forgets the devices, once nobody reads them any more: how many there are later is another matter.
    func clear() {
        countAnew()
        reportTask?.cancel()
        reportTask = nil
        reportTime = nil
        report = nil
        connected = []
    }

    /// Takes a finished report, or its failure, and lists the devices again.
    private func apply(report fresh: Data?) {
        if fresh != nil || hasReportFailed { report = fresh }
        hasReportFailed = fresh == nil
        isCounted = true
        reportTask = nil
        update()
    }

    /// Lists the connected devices from the last report and the current accessory levels,
    /// and tells the app when a device came, went or was renamed.
    private func update() {
        let saved = settings.knownDevices
        let known = saved.mapValues { (name: $0.name, kind: DeviceKind(rawValue: $0.kind) ?? .other) }
        let devices = DeviceBatteryParser.devices(report: report, hid: reader.hidBatteries(), known: known)
        remember(devices, saved: saved)
        let changed = devices.map(Self.identity) != connected.map(Self.identity)
        connected = devices
        if isCounted { hadDevices = !devices.isEmpty }
        if changed { onChange?() }
    }

    /// What a menu bar item shows of a device apart from its level.
    private static func identity(_ device: DeviceBattery) -> [String] {
        [device.id, device.name, device.kind.rawValue]
    }

    /// Saves the name and kind of every connected device, so a chosen one can be named
    /// while it is away, and forgets the oldest-sorting unused ones past ``maxRemembered``.
    private func remember(_ devices: [DeviceBattery], saved: [String: KnownDevice]) {
        var known = saved
        for device in devices {
            known[device.id] = KnownDevice(name: device.name, kind: device.kind.rawValue)
        }
        let excess = known.count - Self.maxRemembered
        if excess > 0 {
            let connected = Set(devices.map(\.id))
            let unused = known.keys.filter { !connected.contains($0) && !isWatched($0) }.sorted()
            for id in unused.prefix(excess) { known[id] = nil }
        }
        if known != saved { settings.knownDevices = known }
    }
}
