import Foundation
import GaugeCore
import SystemKit
import Testing

@testable import BluetoothFeature

/// Pins how device readings are refreshed, remembered and announced.
@MainActor
@Suite(.serialized)
final class DeviceBatteryModelTests {
    private typealias Fixture = BluetoothReportFixture
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private let reader = FakeDeviceBatteryReader()
    private let start = ContinuousClock.now
    private var elapsed: Duration = .zero

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.DeviceBatteryModelTests"

    private func makeModel() -> DeviceBatteryModel {
        DeviceBatteryModel(reader: reader, settings: settings) { [unowned self] in self.start + self.elapsed }
    }

    @Test func firstSeenDeviceIsRemembered() async {
        reader.reportData = Fixture.report(connected: [Fixture.mouse])
        reader.hid = [Fixture.mouseHID()]
        await makeModel().refresh(forceReport: false)
        #expect(settings.knownDevices[Fixture.mouseAddress] == KnownDevice(name: Fixture.mouseName, kind: "mouse"))
    }

    /// Devices seen once and never chosen must not pile up in the saved settings for good.
    @Test func rememberedDevicesAreCappedKeepingChosenAndConnectedOnes() async {
        let chosenAway = "aa:aa:aa:aa:aa:aa"
        var seeded = [chosenAway: KnownDevice(name: "Away Keyboard", kind: "keyboard")]
        for index in 0..<(DeviceBatteryModel.maxRemembered + 8) {
            seeded[String(format: "00:00:00:00:00:%02x", index)] = KnownDevice(name: "Old \(index)", kind: "other")
        }
        settings.knownDevices = seeded
        reader.reportData = Fixture.report(connected: [Fixture.mouse])
        reader.hid = [Fixture.mouseHID()]
        let model = makeModel()
        model.setChosen(true, chosenAway)
        await model.refresh(forceReport: false)
        let known = settings.knownDevices
        #expect(known.count == DeviceBatteryModel.maxRemembered)
        #expect(known[chosenAway] != nil)
        #expect(known[Fixture.mouseAddress] != nil)
    }

    /// One order everywhere: by name, then by address for devices with the same name.
    @Test func devicesAreListedByNameThenAddress() {
        let known = KnownDevice(name: "Mouse", kind: "mouse")
        settings.knownDevices = [
            "dd": known, "bb": known, "ee": known, "aa": known, "cc": known,
            "zz": KnownDevice(name: "Keyboard", kind: "keyboard"),
        ]
        let model = makeModel()
        let ids = ["zz", "aa", "bb", "cc", "dd", "ee"]
        #expect(model.knownByName.map(\.id) == ids)
        for id in ids { model.setChosen(true, id) }
        #expect(model.chosenIDs == ids)
    }

    @Test func chosenButDisconnectedDeviceIsNamedButNotPresent() async throws {
        settings.knownDevices = [Fixture.mouseAddress: KnownDevice(name: Fixture.mouseName, kind: "mouse")]
        let model = makeModel()
        model.setChosen(true, Fixture.mouseAddress)
        await model.refresh(forceReport: false)
        #expect(model.chosenIDs == [Fixture.mouseAddress])
        let item = try #require(DeviceMenuBarItems.items(model: model).first)
        #expect(String(localized: item.title) == Fixture.mouseName)
        #expect(item.isPresent == false)
    }

    @Test func reportIsReadAtMostEvery30Seconds() async {
        let model = makeModel()
        await model.refresh(forceReport: false)
        elapsed = .seconds(10)
        await model.refresh(forceReport: false)
        #expect(reader.reportCount == 1)
        elapsed = .seconds(31)
        await model.refresh(forceReport: false)
        #expect(reader.reportCount == 2)
        await model.refresh(forceReport: true)
        #expect(reader.reportCount == 3)
    }

    @Test func connectingAChosenDeviceFiresOnChangeOnce() async {
        settings.knownDevices = [Fixture.mouseAddress: KnownDevice(name: Fixture.mouseName, kind: "mouse")]
        let model = makeModel()
        model.setChosen(true, Fixture.mouseAddress)
        await model.refresh(forceReport: false)
        var changes = 0
        model.onChange = { changes += 1 }
        reader.reportData = Fixture.report(connected: [Fixture.mouse])
        reader.hid = [Fixture.mouseHID()]
        await model.refresh(forceReport: true)
        await model.refresh(forceReport: true)
        #expect(changes == 1)
        #expect(model.connected.map(\.id) == [Fixture.mouseAddress])
    }

    @Test func levelChangesDoNotFireOnChange() async {
        reader.reportData = Fixture.report(connected: [Fixture.mouse])
        reader.hid = [Fixture.mouseHID(percent: 50)]
        let model = makeModel()
        await model.refresh(forceReport: false)
        var changes = 0
        model.onChange = { changes += 1 }
        reader.hid = [Fixture.mouseHID(percent: 40)]
        await model.refresh(forceReport: false)
        #expect(changes == 0)
        #expect(model.connected.first?.level == 0.4)
    }

    /// A sampler tick never waits for the Bluetooth report: accessory levels update at once,
    /// and the report is applied when it arrives.
    @Test func aSlowReportDoesNotHoldUpARefresh() async {
        settings.knownDevices = [Fixture.mouseAddress: KnownDevice(name: Fixture.mouseName, kind: "mouse")]
        let slow = SlowDeviceBatteryReader(hid: [Fixture.mouseHID()])
        let model = DeviceBatteryModel(reader: slow, settings: settings)
        let started = ContinuousClock.now
        await model.refresh(forceReport: true, waitForReport: false)
        #expect(ContinuousClock.now - started < .seconds(1))
        #expect(model.connected.map(\.level) == [0.5])
    }

    /// When the report can't be read, devices only it reports (AirPods) go away rather than
    /// keep their last levels; accessories the driver reports stay.
    @Test func aFailedReportDropsReportOnlyDevices() async {
        reader.reportData = Fixture.report(connected: [Fixture.mouse, Fixture.buds()])
        reader.hid = [Fixture.mouseHID()]
        let model = makeModel()
        await model.refresh(forceReport: true)
        #expect(model.connected.map(\.id).sorted() == [Fixture.mouseAddress, Fixture.budsAddress].sorted())
        reader.reportData = nil
        await model.refresh(forceReport: true)
        #expect(model.connected.map(\.id) == [Fixture.mouseAddress])
    }

    /// An accessory that reconnects before the next report keeps the name and kind it was
    /// remembered by, instead of "Bluetooth Device".
    @Test func reconnectingAccessoryKeepsItsRememberedName() async throws {
        let known = KnownDevice(name: Fixture.mouseName, kind: "mouse")
        settings.knownDevices = [Fixture.mouseAddress: known]
        reader.reportData = Fixture.report(connected: [])
        reader.hid = [Fixture.mouseHID()]
        let model = makeModel()
        await model.refresh(forceReport: true)
        let mouse = try #require(model.connected.first)
        #expect(mouse.name == Fixture.mouseName)
        #expect(mouse.kind == .mouse)
        #expect(settings.knownDevices[Fixture.mouseAddress] == known)
    }

    /// A device's name changing (the report naming an accessory first seen through the
    /// driver) redraws its menu bar item.
    @Test func renamingADeviceFiresOnChange() async {
        reader.reportData = Fixture.report(connected: [])
        reader.hid = [Fixture.mouseHID()]
        let model = makeModel()
        await model.refresh(forceReport: true)
        var changes = 0
        model.onChange = { changes += 1 }
        reader.reportData = Fixture.report(connected: [Fixture.mouse])
        await model.refresh(forceReport: true)
        #expect(changes == 1)
        #expect(model.connected.first?.name == Fixture.mouseName)
    }

    @Test func choosingADeviceFiresOnChange() {
        let model = makeModel()
        var changes = 0
        model.onChange = { changes += 1 }
        model.setChosen(true, Fixture.mouseAddress)
        #expect(changes == 1)
        #expect(model.isChosen(Fixture.mouseAddress))
        #expect(settings.isEnabled(itemID: "battery.device.\(Fixture.mouseAddress)", default: false))
    }
}

/// Pins the list of devices in Settings: every connected device and every chosen one,
/// by name, so switching one on or off never moves its row.
@MainActor
@Suite(.serialized)
final class DeviceSettingsRowsTests {
    private typealias Fixture = BluetoothReportFixture
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private let reader = FakeDeviceBatteryReader()

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.DeviceSettingsRowsTests"

    @Test func listsConnectedAndChosenDevicesByName() async {
        settings.knownDevices = [
            Fixture.budsAddress: KnownDevice(name: Fixture.budsName, kind: "headphones"),
            "11:22:33:44:55:66": KnownDevice(name: "Old Keyboard", kind: "keyboard"),
        ]
        reader.reportData = Fixture.report(connected: [Fixture.mouse])
        reader.hid = [Fixture.mouseHID()]
        let model = DeviceBatteryModel(reader: reader, settings: settings)
        model.setChosen(true, Fixture.budsAddress)
        await model.refresh(forceReport: true)
        let rows = DeviceSettingsRows.rows(devices: model)
        #expect(rows.map(\.name) == [Fixture.budsName, Fixture.mouseName])
        #expect(rows.map(\.level) == [nil, 0.5])
    }

    @Test func switchingADeviceOnKeepsItsRow() async {
        reader.reportData = Fixture.report(connected: [Fixture.mouse])
        reader.hid = [Fixture.mouseHID()]
        let model = DeviceBatteryModel(reader: reader, settings: settings)
        await model.refresh(forceReport: true)
        model.setChosen(true, Fixture.mouseAddress)
        #expect(DeviceSettingsRows.rows(devices: model).map(\.id) == [Fixture.mouseAddress])
        #expect(model.isChosen(Fixture.mouseAddress))
    }
}

/// A reader whose Bluetooth report takes 30 seconds, like a hung `system_profiler`.
private struct SlowDeviceBatteryReader: DeviceBatteryReading {
    let hid: [HIDAccessoryBattery]

    func hidBatteries() -> [HIDAccessoryBattery] { hid }

    func report() async -> Data? {
        try? await Task.sleep(for: .seconds(30))
        return nil
    }
}
