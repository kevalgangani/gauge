import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import SystemKit

@testable import BatteryFeature
@testable import BluetoothFeature
@testable import CPUFeature
@testable import ClockFeature
@testable import DiskFeature
@testable import GPUFeature
@testable import Gauge
@testable import KeepAwakeFeature
@testable import MemoryFeature
@testable import NetworkFeature
@testable import SensorsFeature
@testable import SoundFeature
@testable import SwitcherFeature

/// Gauge's real modules, the App Switcher and the model of its Settings on a made-up Mac: their
/// settings live in memory, and what they would change on the Mac is only written down.
@MainActor
final class StandInModules {
    let changes = MacChanges()
    let store: TestDefaults
    let settings: SettingsStore
    let sampler = Sampler(interval: .seconds(60))
    let features: [any Feature]
    let appSwitcher: AppSwitcher
    let controller: StatusBarController
    let model: SettingsModel

    /// With what an earlier version `saved`, carried over as at launch. The menu bar can wait for Welcome,
    /// as on the first one.
    init(saved: [String: Any] = [:], isWaitingForWelcome: Bool = false) {
        store = TestDefaults(saved)
        let defaults = store.defaults
        SettingsMigration.run(defaults)
        settings = SettingsStore(defaults: defaults)
        features = Self.makeFeatures(defaults, settings, changes)
        for feature in features where !type(of: feature).isOnByDefault {
            settings.registerModuleDefault(false, feature.featureID)
        }
        let keys = StandInKeys(changes)
        appSwitcher = AppSwitcher(
            engine: SwitcherEngine(
                settings: SwitcherSettings(defaults: defaults),
                keeper: SystemShortcutKeeper(shortcuts: keys, defaults: defaults), keys: keys,
                readConditions: { Conditions() }))
        controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: CombinedQuietActivator(),
            isWaitingForWelcome: isWaitingForWelcome)
        model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
    }

    private static func makeFeatures(
        _ defaults: UserDefaults, _ settings: SettingsStore, _ changes: MacChanges
    ) -> [any Feature] {
        let network = StandInNetwork()
        let networkOptions = NetworkPreferences(defaults: defaults)
        let publicAddress = StandInPublicAddress(changes: changes) { networkOptions.showPublicAddress }
        let audio = StandInAudio(changes)
        let wakefulness = StandInWakefulness(changes)
        return [
            CPUMonitor(reader: StandInCPU(), preferences: CPUPreferences(defaults: defaults), settings: settings),
            GPUMonitor(reader: StandInGPU(), settings: settings),
            MemoryMonitor(
                reader: StandInMemory(), preferences: MemoryPreferences(defaults: defaults), settings: settings),
            SensorsMonitor(
                reader: StandInSensors(), preferences: SensorsPreferences(defaults: defaults),
                temperatureUnit: { .celsius }, settings: settings),
            NetworkMonitor(
                reader: network, preferences: networkOptions,
                locationAccess: StandInLocation(changes), publicAddress: publicAddress, changeWatcher: network,
                configurationReader: network, processReader: network, settings: settings),
            DiskMonitor(
                reader: StandInDisks(), volumeActions: StandInVolumes(changes: changes),
                notificationCenter: NotificationCenter(), settings: settings,
                preferences: DiskPreferences(defaults: defaults)),
            BatteryMonitor(
                reader: StandInBattery(), energyReader: StandInEnergy(), settings: settings,
                preferences: BatteryPreferences(defaults: defaults)),
            BluetoothMonitor(
                reader: StandInMouse(), settings: settings, preferences: BluetoothPreferences(defaults: defaults)),
            SoundMonitor(
                hardware: audio, appSystem: audio, preferences: SoundPreferences(defaults: defaults),
                settings: settings, defaults: defaults),
            KeepAwakeMonitor(
                preferences: KeepAwakePreferences(defaults: defaults), sleep: wakefulness, power: wakefulness,
                clock: wakefulness, notificationCenter: NotificationCenter()),
            ClockMonitor(
                preferences: ClockPreferences(defaults: defaults), ticker: ClockTicker(), place: ClockPlace(),
                settings: settings),
        ]
    }

    /// Everything saved now, as text, so that two moments can be compared.
    var saved: [String: String] {
        (store.defaults.persistentDomain(forName: store.name) ?? [:]).mapValues { value in
            (value as? Data).flatMap { String(bytes: $0, encoding: .utf8) } ?? "\(value)"
        }
    }
}
