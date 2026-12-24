import Foundation
import GaugeCore
import GaugeTestSupport
import SystemKit
import Testing

@testable import BluetoothFeature

/// Pins how device readings are refreshed, remembered and announced.
@MainActor
@Suite(.serialized)
final class DeviceBatteryModelTests {
    private typealias Fixture = BluetoothReportFixture
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore
    private let reader = FakeDeviceBatteryReader()
    private let start = ContinuousClock.now
    private var elapsed: Duration = .zero

    init() throws {
        settings = SettingsStore(defaults: defaults)
    }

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
        settings.setEnabled(true, itemID: DeviceBatteryModel.itemID(chosenAway))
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
        for id in ids { settings.setEnabled(true, itemID: DeviceBatteryModel.itemID(id)) }
        #expect(model.knownByName.map(\.id).filter(model.isChosen) == ids)
    }

    @Test func chosenButDisconnectedDeviceIsNamedButNotPresent() async throws {
        settings.knownDevices = [Fixture.mouseAddress: KnownDevice(name: Fixture.mouseName, kind: "mouse")]
        let model = makeModel()
        settings.setEnabled(true, itemID: DeviceBatteryModel.itemID(Fixture.mouseAddress))
        await model.refresh(forceReport: false)
        #expect(model.knownByName.map(\.id).filter(model.isChosen) == [Fixture.mouseAddress])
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
        settings.setEnabled(true, itemID: DeviceBatteryModel.itemID(Fixture.mouseAddress))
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

    /// One report that can't be read changes nothing. After two in a row the devices only it reports
    /// (AirPods) go away rather than keep their last levels; accessories the driver reports stay.
    @Test func twoFailedReportsDropReportOnlyDevices() async {
        reader.reportData = Fixture.report(connected: [Fixture.mouse, Fixture.buds()])
        reader.hid = [Fixture.mouseHID()]
        let model = makeModel()
        await model.refresh(forceReport: true)
        let both = [Fixture.mouseAddress, Fixture.budsAddress].sorted()
        #expect(model.connected.map(\.id).sorted() == both)
        reader.reportData = nil
        await model.refresh(forceReport: true)
        #expect(model.connected.map(\.id).sorted() == both)
        reader.reportData = Fixture.report(connected: [Fixture.mouse, Fixture.buds()])
        await model.refresh(forceReport: true)
        reader.reportData = nil
        await model.refresh(forceReport: true)
        #expect(model.connected.map(\.id).sorted() == both)
        await model.refresh(forceReport: true)
        #expect(model.connected.map(\.id) == [Fixture.mouseAddress])
    }

    /// A report still being read when they are forgotten doesn't bring them back.
    @Test func whatIsForgottenStaysForgotten() async {
        reader.reportData = Fixture.report(connected: [Fixture.buds()])
        let model = makeModel()
        await model.refresh(forceReport: true)
        #expect(model.countText == "1 device")
        await model.refresh(forceReport: true, waitForReport: false)
        model.clear()
        #expect(await waitUntil { reader.reportCount == 2 })
        // Once whatever the report brought has had its turn.
        for _ in 0..<20 { await Task.yield() }
        #expect(model.connected.isEmpty)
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
