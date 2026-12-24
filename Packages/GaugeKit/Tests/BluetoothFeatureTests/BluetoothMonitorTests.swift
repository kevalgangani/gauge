import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import BluetoothFeature

private typealias Fixture = BluetoothReportFixture

/// A monitor over isolated settings and a fake reader.
@MainActor private struct Harness {
    let store = TestDefaults()
    let reader = FakeDeviceBatteryReader()
    let settings: SettingsStore

    init(known: [String: KnownDevice] = [:]) {
        settings = SettingsStore(defaults: store.defaults)
        settings.knownDevices = known
    }

    func monitor() -> BluetoothMonitor {
        BluetoothMonitor(
            reader: reader, settings: settings, preferences: BluetoothPreferences(defaults: store.defaults))
    }

    /// A monitor whose AirPods, chosen, are connected with buds at 68 % and 67 %.
    func monitorWithBuds() async -> BluetoothMonitor {
        reader.reportData = Fixture.report(connected: [Fixture.buds()])
        let monitor = monitor()
        settings.setEnabled(true, itemID: budsItemID)
        await monitor.devices.refresh(forceReport: true)
        return monitor
    }
}

private let mouse = KnownDevice(name: Fixture.mouseName, kind: "mouse")
private let buds = KnownDevice(name: Fixture.budsName, kind: "headphones")
private let budsItemID = "battery.device.\(Fixture.budsAddress)"
private let mouseItemID = "battery.device.\(Fixture.mouseAddress)"

/// Runs `monitor` on a sampler until a few ticks have passed.
@MainActor private func run(_ monitor: BluetoothMonitor) async {
    let sampler = Sampler(interval: .milliseconds(5))
    var count = 0
    let probe = sampler.subscribe { count += 1 }
    monitor.start(sampler: sampler)
    sampler.start()
    #expect(await waitUntil { count >= 3 })
    monitor.stop()
    sampler.stop()
    probe.cancel()
}

@Suite(.serialized) @MainActor struct BluetoothMonitorTests {
    @Test func isThereOnEveryMacWithNothingToShowAtFirst() {
        let harness = Harness()
        defer { harness.store.cleanUp() }
        let monitor = harness.monitor()
        #expect(BluetoothMonitor.id == "bluetooth")
        #expect(monitor.isAvailable)
        #expect(monitor.menuBarItems.isEmpty)
        #expect(monitor.relatedValue == nil)
        #expect(monitor.settingsSections(in: .menuBar) != nil)
    }

    @Test func everyKnownDeviceIsAnItemThatIsOffByDefault() throws {
        let harness = Harness(known: [Fixture.mouseAddress: mouse, Fixture.budsAddress: buds])
        defer { harness.store.cleanUp() }
        let items = harness.monitor().menuBarItems
        #expect(items.map(\.id) == [budsItemID, mouseItemID])
        let item = try #require(items.first)
        #expect(!item.defaultEnabled && !item.isPresent && !item.isWatched)
        #expect(item.supportedStyles == [.value])
        // The device's own name, never looked up in a string catalog.
        #expect(item.title.table == LocalizedStringResource.verbatimTable)
        #expect(item.warningSettingsID == "battery.devices")
    }

    @Test func aChosenDeviceThatDisconnectsKeepsItsPlace() async {
        let harness = Harness(known: [Fixture.mouseAddress: mouse])
        defer { harness.store.cleanUp() }
        let monitor = await harness.monitorWithBuds()
        let ids = monitor.menuBarItems.map(\.id)
        harness.reader.reportData = Fixture.report(connected: [])
        await monitor.devices.refresh(forceReport: true)
        #expect(monitor.menuBarItems.map(\.id) == ids)
        #expect(monitor.menuBarItems.first?.isPresent == false)
    }

    @Test func deviceItemReadsTheLowerBud() async throws {
        let harness = Harness()
        defer { harness.store.cleanUp() }
        let monitor = await harness.monitorWithBuds()
        let item = try #require(monitor.menuBarItems.first)
        #expect(item.id == budsItemID && item.isPresent)
        #expect(item.reading().valueText == Formatters.percent(0.67))
        #expect(item.options(in: harness.settings).warningEnabled)
    }

    /// Devices share one alert like they share one warning, only the chosen ones raise it, and
    /// a device that goes away has no value rather than a normal one.
    @Test func devicesShareOneAlert() async {
        let harness = Harness(known: [Fixture.mouseAddress: mouse])
        defer { harness.store.cleanUp() }
        let monitor = await harness.monitorWithBuds()
        #expect(monitor.alertItems(in: harness.settings).isEmpty)
        harness.settings.setAlertEnabled(true, itemID: DeviceMenuBarItems.warningSettingsID)
        #expect(monitor.alertItems(in: harness.settings).map(\.id) == [budsItemID])
        let away = DeviceMenuBarItems.reading(nil, kind: .other, name: "Buds")
        #expect(away.warningValue == nil && away.warningApplies)
        harness.settings.setEnabled(false, itemID: budsItemID)
        #expect(monitor.alertItems(in: harness.settings).isEmpty)
    }

    /// "Notify Me" reads back what was saved, so it can be turned off again, also for a device
    /// that isn't chosen and so raises no alert.
    @Test func theAlertOfAnUnchosenDeviceIsKeptButNotRaised() throws {
        let harness = Harness(known: [Fixture.mouseAddress: mouse])
        defer { harness.store.cleanUp() }
        let monitor = harness.monitor()
        let item = try #require(monitor.menuBarItems.first)
        harness.settings.setAlertEnabled(true, itemID: item.warningSettingsID)
        #expect(item.isAlertOn(in: harness.settings))
        #expect(monitor.alertItems(in: harness.settings).isEmpty)
        harness.settings.setAlertEnabled(false, itemID: item.warningSettingsID)
        #expect(!item.isAlertOn(in: harness.settings))
    }

    @Test func deviceItemTurnsRedBelowTheSharedThreshold() async throws {
        let harness = Harness()
        defer { harness.store.cleanUp() }
        let monitor = await harness.monitorWithBuds()
        harness.settings.setWarningThreshold(0.4, itemID: DeviceMenuBarItems.warningSettingsID)
        let item = try #require(monitor.menuBarItems.first)
        #expect(item.options(in: harness.settings).warningThreshold == 0.4)
        #expect(item.reading().warningValue == 0.67)
        #expect(item.warningRule?.comparison == .below)
    }

    /// The app starts it only for somebody: an item, an alert or a Combined reading of a device, or a line
    /// about Bluetooth in another module's dropdown. Then it reads, whether a device is chosen or not, and
    /// says how many there are.
    @Test func itReadsWhileItIsStartedAndForgetsWhenItStops() async {
        let harness = Harness()
        defer { harness.store.cleanUp() }
        harness.reader.reportData = Fixture.report(connected: [Fixture.mouse, Fixture.buds()])
        harness.reader.hid = [Fixture.mouseHID()]
        let monitor = harness.monitor()
        #expect(harness.reader.reportCount == 0)
        let sampler = Sampler(interval: .milliseconds(5))
        monitor.start(sampler: sampler)
        #expect(await waitUntil { monitor.relatedValue == "2 devices" })
        harness.reader.hid = [Fixture.mouseHID(percent: 40)]
        sampler.start()
        #expect(await waitUntil { monitor.devices.device(Fixture.mouseAddress)?.level == 0.4 })
        // One report when it starts, and then at most every 30 seconds.
        #expect(harness.reader.reportCount == 1)
        monitor.stop()
        sampler.stop()
        #expect(monitor.devices.connected.isEmpty)
        // Stopped before the first reading had its turn.
        monitor.start(sampler: sampler)
        monitor.stop()
        for _ in 0..<20 { await Task.yield() }
        #expect(harness.reader.reportCount == 1 && monitor.devices.connected.isEmpty)
    }

    /// The line in Battery's dropdown stands there from the start when there were devices the last time, so
    /// that nothing below it moves, but without how many there were. The mouse is known at once and the
    /// AirPods only with the report, and the line never counts the mouse alone.
    @Test func theCountComesWithTheFirstReport() async {
        let harness = Harness()
        defer { harness.store.cleanUp() }
        harness.reader.hid = [Fixture.mouseHID()]
        harness.reader.reportData = Fixture.report(connected: [Fixture.mouse, Fixture.buds()])
        let monitor = harness.monitor()
        // Nil is no line, and an empty value one that is loading.
        for before in [nil, ""] {
            var said = [monitor.relatedValue]
            let watching = Task {
                while !Task.isCancelled {
                    if said.last != monitor.relatedValue { said.append(monitor.relatedValue) }
                    await Task.yield()
                }
            }
            monitor.start(sampler: Sampler())
            #expect(await waitUntil { said.last == "2 devices" })
            watching.cancel()
            #expect(said == [before, "2 devices"])
            monitor.stop()
        }
        #expect(monitor.relatedValue == "")
        // Settings read them meanwhile, and that isn't the first report after the start either.
        await monitor.devices.refresh(forceReport: true)
        #expect(monitor.relatedValue == "2 devices")
        monitor.start(sampler: Sampler())
        #expect(monitor.relatedValue == "")
        #expect(await waitUntil { monitor.relatedValue == "2 devices" })
        monitor.stop()
    }

    /// A line that opens again much later must not say how many there were.
    @Test func startingAgainReadsAgain() async {
        let harness = Harness()
        defer { harness.store.cleanUp() }
        harness.reader.reportData = Fixture.report(connected: [Fixture.buds()])
        let monitor = harness.monitor()
        monitor.start(sampler: Sampler())
        #expect(await waitUntil { monitor.relatedValue == "1 device" })
        monitor.stop()
        harness.reader.reportData = Fixture.report(connected: [])
        monitor.start(sampler: Sampler())
        #expect(await waitUntil { monitor.relatedValue == nil })
        #expect(harness.reader.reportCount == 2)
        monitor.stop()
        // None the last time, so no line until there is one again.
        #expect(monitor.relatedValue == nil)
    }

    @Test func aDeviceInTheMenuBarIsSampled() async {
        let harness = Harness(known: [Fixture.mouseAddress: mouse])
        defer { harness.store.cleanUp() }
        harness.settings.setEnabled(true, itemID: mouseItemID)
        await run(harness.monitor())
        #expect(harness.reader.reportCount > 0)
    }

    @Test func aDeviceReadInCombinedIsSampled() async {
        let harness = Harness(known: [Fixture.mouseAddress: mouse])
        defer { harness.store.cleanUp() }
        harness.settings.isCombinedEnabled = true
        harness.settings.combinedEntries = [CombinedEntry(templateID: mouseItemID, style: .value)]
        let monitor = harness.monitor()
        #expect(monitor.menuBarItems.first?.isWatched == true)
        await run(monitor)
        #expect(harness.reader.reportCount > 0)
    }

    @Test func openingTheDropdownReadsTheDevicesAndSaysHowMany() async throws {
        let harness = Harness()
        defer { harness.store.cleanUp() }
        harness.reader.reportData = Fixture.report(connected: [Fixture.mouse, Fixture.buds()])
        harness.reader.hid = [Fixture.mouseHID()]
        let monitor = harness.monitor()
        monitor.start(sampler: Sampler())
        #expect(await waitUntil { monitor.devices.connected.count >= 2 })
        let reports = harness.reader.reportCount
        monitor.detailDidOpen()
        #expect(await waitUntil { harness.reader.reportCount > reports })
        #expect(monitor.relatedValue == "2 devices")
        // Without a ring to say something, Combined says it beside the name.
        let block = HostedView(CombinedBlock(monitor) {})
        #expect(try await block.elements().first?.spoken == "Bluetooth, 2 devices")
        monitor.detailDidClose()
    }

    @Test func airPodsAsOneItemKeepsItsKey() {
        let harness = Harness()
        defer { harness.store.cleanUp() }
        #expect(!BluetoothPreferences(defaults: harness.store.defaults).airPodsAsOneItem)
        harness.store.defaults.set(true, forKey: "battery.airPodsAsOneItem")
        #expect(BluetoothPreferences(defaults: harness.store.defaults).airPodsAsOneItem)
    }

    @Test func theDropdownsOpenBluetoothSettings() {
        let harness = Harness(known: [Fixture.mouseAddress: mouse])
        defer { harness.store.cleanUp() }
        let monitor = harness.monitor()
        #expect(monitor.menuItems.map(\.id) == ["bluetoothSettings"])
        #expect(BluetoothDropdown.sections.map(\.id) == ["overview", "apps"])
        #expect(BluetoothDropdown.sections.first.map { String(localized: $0.title) } == "Devices")
        #expect(monitor.historyCharts.isEmpty)
    }
}
