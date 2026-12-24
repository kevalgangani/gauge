import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// What the Welcome window's tests start from: a Mac with every module, settings and a login item of
/// their own.
@MainActor
class WelcomeTestCase {
    let defaults = TestDefaults().defaults
    let settings: SettingsStore
    let loginItem = FakeLoginItem()

    init() {
        settings = SettingsStore(defaults: defaults)
    }

    /// The modules in the order the app registers them.
    static let everyModule: [any Feature] = [
        WelcomeFeature<CPUPageID>(["cpu": true, "cpu.cores": false]), WelcomeFeature<GPUWelcomeID>(["cpu.gpu": false]),
        WelcomeFeature<MemoryPageID>(["memory": true]),
        WelcomeFeature<SensorsWelcomeID>(["temperature": true, "fans": false]),
        WelcomeFeature<NetworkWelcomeID>(["network": true]), WelcomeFeature<DiskWelcomeID>(["disk": false]),
        WelcomeFeature<BatteryWelcomeID>(["battery": true]), WelcomeFeature<BluetoothWelcomeID>([:]),
        WelcomeFeature<SoundPageID>(["sound.volume": false, "sound.microphone": false]),
        WelcomeFeature<KeepAwakeWelcomeID>(["keepAwake": false]), WelcomeFeature<ClockWelcomeID>(["clock": true]),
    ]

    private(set) var controller: StatusBarController?
    private(set) var settingsModel: SettingsModel?

    /// A Welcome model on a Mac with `features`.
    func makeModel(_ features: [any Feature] = everyModule, hiding hidden: Set<String> = []) -> WelcomeModel {
        let sampler = Sampler()
        // As at launch.
        for feature in features where !type(of: feature).isOnByDefault {
            settings.registerModuleDefault(false, feature.featureID)
        }
        let controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, isWaitingForWelcome: !settings.hasSeenWelcome)
        self.controller = controller
        let settingsModel = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        self.settingsModel = settingsModel
        return WelcomeModel(
            settingsModel: settingsModel, settings: settings, loginItem: loginItem, unavailableItemIDs: hidden)
    }

    /// `everyModule` with another one in place of the one with the same id.
    func modules(with other: any Feature) -> [any Feature] {
        Self.everyModule.map { $0.featureID == other.featureID ? other : $0 }
    }

    func row(_ model: WelcomeModel, _ id: FeatureID) throws -> WelcomeModel.Row {
        try #require(model.rows.first { $0.id == id })
    }

    func on(_ model: WelcomeModel) -> [FeatureID] { model.rows.filter(model.isOn).map(\.id) }
}

enum GPUWelcomeID: CombinedTestID { static let id: FeatureID = "gpu" }
enum DiskWelcomeID: CombinedTestID { static let id: FeatureID = "disk" }
enum SensorsWelcomeID: CombinedTestID { static let id: FeatureID = "sensors" }
enum NetworkWelcomeID: CombinedTestID { static let id: FeatureID = "network" }
enum BatteryWelcomeID: CombinedTestID { static let id: FeatureID = "battery" }
enum BluetoothWelcomeID: CombinedTestID { static let id: FeatureID = "bluetooth" }
enum KeepAwakeWelcomeID: CombinedTestID { static let id: FeatureID = "keepAwake" }
enum ClockWelcomeID: CombinedTestID { static let id: FeatureID = "clock" }

/// A module with the given items, each on or off by default. Clock is off until it is turned on.
@MainActor
final class WelcomeFeature<ID: CombinedTestID>: Feature {
    static var id: FeatureID { ID.id }
    static var displayName: LocalizedStringResource { LocalizedStringResource(stringLiteral: ID.id.rawValue) }
    static var symbolName: String { "circle" }
    static var tint: Color { .orange }
    static var isOnByDefault: Bool { ID.id != "clock" }

    let isAvailable: Bool
    var items: KeyValuePairs<String, Bool>
    /// The devices that aren't connected.
    var absent: Set<String> = []
    private(set) var isRunning = false
    private(set) var openDetails = 0

    init(_ items: KeyValuePairs<String, Bool>, isAvailable: Bool = true) {
        self.items = items
        self.isAvailable = isAvailable
    }

    var menuBarItems: [MenuBarItem] {
        items.map { id, isOn in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: "circle", tint: .gray, defaultEnabled: isOn,
                isPresent: !absent.contains(id),
                reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        }
    }

    private var onItemsChange: (@MainActor () -> Void)?
    func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) { onItemsChange = onChange }
    /// As when a device connects.
    func reportItems() { onItemsChange?() }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { isRunning = true }
    func stop() { isRunning = false }
    func detailDidOpen() { openDetails += 1 }
    func detailDidClose() { openDetails -= 1 }
}
