import GaugeCore
import GaugeTestSupport
import Testing

@testable import NetworkFeature

/// The picture of the dropdown in Settings reads the processes once.
@Suite @MainActor struct NetworkProcessOnceTests {
    @Test func readOnceItStopsAfterOneList() async {
        let reader = FakeProcessReader()
        let model = NetworkProcessModel(reader: reader, pause: .milliseconds(5))
        model.reading.openPreview()
        model.open()
        #expect(await waitUntil { !model.isSampling })
        #expect(reader.readCount == 1)
        // Asked again on a later tick or an option of something else, it keeps the list.
        model.open()
        #expect(!model.isSampling)
        model.reading.readAgain()
        model.open()
        #expect(await waitUntil { !model.isSampling && reader.readCount == 2 })
        // An open dropdown stays live.
        model.reading.openDetail()
        model.open()
        #expect(await waitUntil { reader.readCount >= 4 })
        model.close()
    }

    /// Opening beside the picture goes on reading, and the list stays on screen meanwhile.
    @Test func aDropdownBesideThePictureKeepsItsList() async throws {
        let processes = FakeProcessReader([.success([ProcessTraffic(pid: 7, name: "busy", download: 10, upload: 5)])])
        let store = TestDefaults()
        defer { store.cleanUp() }
        let monitor = NetworkMonitor(
            reader: FakeNetworkReader(MadeUpNetwork.snapshots),
            preferences: NetworkPreferences(defaults: store.defaults), locationAccess: FakeLocationAccess(),
            publicAddress: FakePublicAddress.both(), changeWatcher: FakeNetworkChangeWatcher(),
            configurationReader: FakeConfigurationReader(MadeUpNetwork.configuration),
            processReader: processes, settings: SettingsStore(defaults: store.defaults))
        monitor.previewDidOpen()
        #expect(await waitUntil { !monitor.processes.isSampling && monitor.processes.processes != nil })
        let listed = monitor.processes.processes
        monitor.detailDidOpen()
        #expect(monitor.processes.processes == listed && monitor.processes.isSampling)
        #expect(await waitUntil { processes.readCount >= 2 })
        #expect(monitor.processes.processes?.isEmpty == false)
        monitor.detailDidClose()
        monitor.previewDidClose()
    }

    /// Asleep, a dropdown that closes leaves the picture's list for when the Mac wakes.
    @Test func aDropdownThatClosesWhilePausedReadsNothing() async {
        let processes = FakeProcessReader([.success([ProcessTraffic(pid: 7, name: "busy", download: 10, upload: 5)])])
        let store = TestDefaults()
        defer { store.cleanUp() }
        let monitor = NetworkMonitor(
            reader: FakeNetworkReader(MadeUpNetwork.snapshots),
            preferences: NetworkPreferences(defaults: store.defaults), locationAccess: FakeLocationAccess(),
            publicAddress: FakePublicAddress.both(), changeWatcher: FakeNetworkChangeWatcher(),
            configurationReader: FakeConfigurationReader(MadeUpNetwork.configuration),
            processReader: processes, settings: SettingsStore(defaults: store.defaults))
        monitor.previewDidOpen()
        monitor.detailDidOpen()
        monitor.setPaused(true)
        monitor.detailDidClose()
        #expect(!monitor.processes.isSampling)
        monitor.setPaused(false)
        #expect(monitor.processes.isSampling)
        monitor.previewDidClose()
    }

    @Test func anOptionOfTheListReadsThePictureItsListAgain() async throws {
        let processes = FakeProcessReader([.success([ProcessTraffic(pid: 7, name: "busy", download: 10, upload: 5)])])
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = NetworkPreferences(defaults: store.defaults)
        let monitor = NetworkMonitor(
            reader: FakeNetworkReader(MadeUpNetwork.snapshots), preferences: preferences,
            locationAccess: FakeLocationAccess(), publicAddress: FakePublicAddress.both(),
            changeWatcher: FakeNetworkChangeWatcher(),
            configurationReader: FakeConfigurationReader(MadeUpNetwork.configuration),
            processReader: processes, settings: SettingsStore(defaults: store.defaults))
        monitor.previewDidOpen()
        #expect(await waitUntil { !monitor.processes.isSampling && processes.readCount == 1 })
        preferences.processes.groupsProcesses.toggle()
        #expect(await waitUntil { !monitor.processes.isSampling && processes.readCount == 2 })
        #expect(monitor.processes.processes?.isEmpty == false)
        monitor.previewDidClose()
    }
}
