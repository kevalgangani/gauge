import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SystemKit
import Testing

@testable import BatteryFeature
@testable import BluetoothFeature
@testable import CPUFeature
@testable import DiskFeature
@testable import GPUFeature
@testable import GaugeFeatures
@testable import SensorsFeature

/// Someone who comes from 1.7.0 finds the menu bar they left: the same items in the same order, with
/// their look, limits and alerts, the same Combined, and the same sections in the dropdowns of CPU and
/// Disk, whose sections have switches of their own beside the list's.
///
/// What 1.7.0 showed was written down by the code of that release, from the same settings and the same
/// pretended Mac: Answers170/answers.sh does it again.
@Suite(.serialized) @MainActor struct MenuBarOf170Tests {
    private let store = TestDefaults()

    @Test(arguments: UserOf170.allCases)
    func theMenuBarStaysAsItWas(user: UserOf170) async throws {
        defer { store.cleanUp() }
        let saved = user.settings(from: try SavedSettings.from170())
        for (key, value) in saved { store.defaults.set(value, forKey: key) }
        let settings = SettingsStore(defaults: store.defaults)
        let mac = await PretendedMac(defaults: store.defaults)
        let features = FeatureRegistry.makeAll(migrating: store.defaults) { mac.features() }

        // The overview at the top of a dropdown is new, too.
        var lines = MenuBarDescription.lines(features: features, settings: settings, ignoring: ["overview"])
        // The Clock is new. It has a place, but nobody sees it until they turn it on.
        #expect(lines.firstIndex(of: "(clock) text").map { lines.remove(at: $0) } != nil)
        var expected = Self.menuBar[user]
        if saved["dropdown.cpu.sections"] == nil {
            // The redesign has the cores above the load average until someone moves them.
            expected = expected?.map { $0.replacing("loadAverage cores", with: "cores loadAverage") }
        }
        #expect(lines == expected)
    }

    /// The one known difference: settings brought along from a Mac with fans to one without. 1.7.0 knew
    /// that the reading isn't there; the saved settings alone don't say, so Combined shows Sensors too.
    @Test func aFanReadingOfAnotherMacCountsForSensors() async {
        defer { store.cleanUp() }
        store.defaults.set(true, forKey: "combined.enabled")
        store.defaults.set(["fans:value", "cpu.gpu:ring"], forKey: "combined.entries")
        let mac = await PretendedMac(defaults: store.defaults, fanCount: 0)
        let features = FeatureRegistry.makeAll(migrating: store.defaults) { mac.features() }
        let lines = MenuBarDescription.lines(
            features: features, settings: SettingsStore(defaults: store.defaults), ignoring: [])
        #expect(lines.contains("Combined shows sensors cpu"))
        #expect(!lines.contains { $0.hasPrefix("Combined reads fans") })
    }

    /// Modules that were never split keep their switch, and each new one takes that of its old module.
    @Test func everyModuleKeepsItsSwitch() throws {
        defer { store.cleanUp() }
        for (key, value) in try SavedSettings.from170() { store.defaults.set(value, forKey: key) }
        let settings = SettingsStore(defaults: store.defaults)
        let off = FeatureRegistry.makeAll(migrating: store.defaults) { FeatureRegistry.makeAll() }
            .map(\.featureID).filter { !settings.isModuleEnabled($0) }
        #expect(off == ["cpu", "gpu", "battery", "bluetooth", "clock"])
    }

    /// Printed by Answers170/answers.sh.
    private static let menuBar: [UserOf170: [String]] = [
        .changedEverything: [
            "(cpu) graph with value #FF8800FF wide small semibold red at 0.85",
            "spacer wide",
            "(cpu#2) value #00AAFFFF narrow small medium red at 0.85",
            "(cpu.gpu) ring",
            "temperature value red at 95.0",
            "disk.volume.1A2B3C4D bar",
            "memory value red at 1.0",
            "network value",
            "(battery) value red at 0.2",
            "(battery.device.aa-bb-cc-dd-ee-ff) value red at 0.2",
            "combined",
            "Combined reads temperature value red at 95.0",
            "Combined shows memory",
            "cpu lists processes graph gpu apps",
            "disk lists volumes notMounted apps",
        ],
        .hasEveryModuleOn: [
            "cpu graph with value #FF8800FF wide small semibold red at 0.85 notifies",
            "spacer wide",
            "cpu#2 value #00AAFFFF narrow small medium red at 0.85 notifies",
            "cpu.gpu ring",
            "temperature value red at 95.0",
            "disk.volume.1A2B3C4D bar",
            "memory value red at 1.0",
            "network value",
            "battery value red at 0.2",
            "battery.device.aa-bb-cc-dd-ee-ff value red at 0.2",
            "combined",
            "Combined reads cpu graph with value #FF0000FF wide small semibold red at 0.85",
            "Combined reads cpu.gpu ring",
            "Combined reads temperature value red at 95.0",
            "Combined reads battery.device.aa-bb-cc-dd-ee-ff value red at 0.2",
            "Combined shows memory cpu",
            "cpu lists processes graph gpu apps",
            "disk lists volumes notMounted apps",
        ],
        .neverChoseCombinedsModules: [
            "cpu graph with value #FF8800FF wide small semibold red at 0.85 notifies",
            "spacer wide",
            "cpu#2 value #00AAFFFF narrow small medium red at 0.85 notifies",
            "cpu.gpu ring",
            "temperature value red at 95.0",
            "disk.volume.1A2B3C4D bar",
            "memory value red at 1.0",
            "network value",
            "battery value red at 0.2",
            "battery.device.aa-bb-cc-dd-ee-ff value red at 0.2",
            "combined",
            "Combined reads cpu graph with value #FF0000FF wide small semibold red at 0.85",
            "Combined reads cpu.gpu ring",
            "Combined reads temperature value red at 95.0",
            "Combined reads battery.device.aa-bb-cc-dd-ee-ff value red at 0.2",
            "Combined shows cpu sensors battery",
            "cpu lists processes graph gpu apps",
            "disk lists volumes notMounted apps",
        ],
        .hasLeftoversInCombined: [
            "cpu graph with value #FF8800FF wide small semibold red at 0.85 notifies",
            "spacer wide",
            "cpu#2 value #00AAFFFF narrow small medium red at 0.85 notifies",
            "cpu.gpu ring",
            "temperature value red at 95.0",
            "disk.volume.1A2B3C4D bar",
            "memory value red at 1.0",
            "network value",
            "battery value red at 0.2",
            "battery.device.aa-bb-cc-dd-ee-ff value red at 0.2",
            "combined",
            "Combined reads network graph",
            "Combined reads cpu.gpu ring",
            "Combined shows network cpu",
            "cpu lists processes graph gpu apps",
            "disk lists volumes notMounted apps",
        ],
        .showsOnlyTheGPU: [
            "cpu.gpu value",
            "cpu lists graph gpu loadAverage cores processes apps",
            "disk lists activity volumes networkDisks removable apps",
        ],
        .hidTheCores: [
            "cpu value",
            "memory value red at 1.0",
            "temperature value red at 95.0",
            "network value",
            "battery value red at 0.2",
            "cpu lists graph gpu loadAverage processes apps",
            "disk lists activity volumes networkDisks removable apps",
        ],
        .arrangedTheSections: [
            "cpu value",
            "memory value red at 1.0",
            "temperature value red at 95.0",
            "network value",
            "battery value red at 0.2",
            "cpu lists processes loadAverage cores graph gpu apps",
            "disk lists activity volumes networkDisks removable apps",
        ],
        .hasBrokenSettings: [
            "(cpu) value red at 0.9",
            "memory value red at 1.0",
            "temperature value red at 95.0",
            "network value",
            "battery value red at 0.2",
            "(combined)",
            "Combined shows ",
            "cpu lists graph gpu loadAverage processes apps",
            "disk lists activity volumes networkDisks removable apps",
        ],
        .changedNothing: [
            "cpu value",
            "memory value red at 1.0",
            "temperature value red at 95.0",
            "network value",
            "battery value red at 0.2",
            "cpu lists graph gpu loadAverage cores processes apps",
            "disk lists activity volumes networkDisks removable apps",
        ],
    ]
}

/// A Mac that is the same for both versions: a GPU, a battery, two disks and a mouse.
@MainActor
private struct PretendedMac {
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private let fanCount: Int
    private let disk: DiskMonitor
    private let bluetooth: BluetoothMonitor

    /// Reads the disks and the mouse, which are items only while they are there.
    init(defaults: UserDefaults, fanCount: Int = 2) async {
        self.defaults = defaults
        self.fanCount = fanCount
        settings = SettingsStore(defaults: defaults)
        disk = DiskMonitor(
            reader: TwoDisks(), volumeActions: SystemVolumeActions(), notificationCenter: NotificationCenter(),
            settings: settings, preferences: DiskPreferences(defaults: defaults))
        bluetooth = BluetoothMonitor(
            reader: OneMouse(), settings: settings, preferences: BluetoothPreferences(defaults: defaults))
        await disk.model.refreshVolumeList()
        await bluetooth.devices.refresh(forceReport: true)
    }

    /// The app's own list of modules, with those that read hardware or settings of this Mac replaced.
    func features() -> [any Feature] {
        let pretended: [any Feature] = [
            CPUMonitor(reader: NoCPU(), preferences: CPUPreferences(defaults: defaults), settings: settings),
            GPUMonitor(reader: SteadyGPU(), settings: settings),
            SensorsMonitor(
                reader: SilentSensors(fanCount: fanCount), preferences: SensorsPreferences(defaults: defaults),
                settings: settings),
            disk,
            BatteryMonitor(
                reader: SteadyBattery(), settings: settings, preferences: BatteryPreferences(defaults: defaults)),
            bluetooth,
        ]
        return FeatureRegistry.makeAll().map { real in
            pretended.first { $0.featureID == real.featureID } ?? real
        }
    }
}

private struct OneMouse: DeviceBatteryReading {
    func hidBatteries() -> [HIDAccessoryBattery] {
        [HIDAccessoryBattery(address: "aa-bb-cc-dd-ee-ff", product: "Magic Mouse", percent: 50)]
    }
    func report() async -> Data? { nil }
}
