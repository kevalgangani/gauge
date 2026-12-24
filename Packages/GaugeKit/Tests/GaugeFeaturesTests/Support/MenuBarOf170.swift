import Foundation
import GaugeCore
import GaugeUI
import SystemKit

@testable import CPUFeature
@testable import DiskFeature
@testable import SensorsFeature

/// The menu bar that a set of saved settings gives, in words, one line for each item, so that it can
/// be compared with what 1.7.0 made of the same settings.
@MainActor
enum MenuBarDescription {
    /// Every instance in menu bar order with its look, its limit and whether it notifies; then the
    /// Combined item's readings and dropdown; and the sections of CPU's and Disk's dropdowns except
    /// those with an id in `ignored`.
    static func lines(features: [any Feature], settings: SettingsStore, ignoring ignored: Set<String>) -> [String] {
        let alerting = Set(
            features.filter { settings.isModuleEnabled($0.featureID) }
                .flatMap { $0.alertItems(in: settings) }.map(\.id))
        var lines = MenuBarLayout.instances(features: features, settings: settings).map { instance -> String in
            let place = instance.isShown ? instance.id : "(\(instance.id))"
            guard let item = instance.item else {
                return instance.isSpacer ? "\(place) \(settings.spacerWidth(id: instance.id).rawValue)" : place
            }
            let look = look(item.options(in: settings, instanceID: instance.id), of: item)
            return "\(place) \(look)\(alerting.contains(item.id) ? " notifies" : "")"
        }
        if settings.isCombinedEnabled {
            lines += CombinedLayout.labelEntries(features: features, settings: settings)
                .map { "Combined reads \($0.item.id) \(look($0.options, of: $0.item))" }
            let modules = CombinedLayout.dropdownFeatures(features: features, settings: settings)
                .map(\.featureID.rawValue)
            lines.append("Combined shows \(modules.joined(separator: " "))")
        }
        for id in ["cpu", "disk"] as [FeatureID] {
            let sections = features.first { $0.featureID == id }?.dropdownCustomization?.visibleSectionIDs ?? []
            lines.append("\(id.rawValue) lists \(sections.filter { !ignored.contains($0) }.joined(separator: " "))")
        }
        return lines
    }

    private static func look(_ options: MenuBarOptions, of item: MenuBarItem) -> String {
        var words = [options.style.rawValue]
        if options.showValue { words.append("with value") }
        let look = options.appearance
        if let color = look.color { words.append(color.hex) }
        if look.graphWidth != MenuBarAppearance.standard.graphWidth { words.append(look.graphWidth.rawValue) }
        if look.textSize != MenuBarAppearance.standard.textSize { words.append(look.textSize.rawValue) }
        if let weight = look.textWeight { words.append(weight.rawValue) }
        if options.warningEnabled { words.append("red at \(options.warningThreshold)") }
        return words.joined(separator: " ")
    }
}

/// A Mac with a startup disk and one external one, whose UUID is that of the fixture.
struct TwoDisks: DiskReading {
    struct Failure: Error {}
    func readActivity() throws -> DiskActivitySnapshot { throw Failure() }
    func readStartupVolume() throws -> VolumesSnapshot { throw Failure() }
    func readVolumes(measuring uuids: Set<String>?) throws -> VolumesSnapshot {
        let volumes = [("/", "Macintosh HD", true, "MAIN"), ("/Volumes/Backup", "Backup", false, "1A2B3C4D")]
        return VolumesSnapshot(
            volumes: volumes.map { id, name, isStartup, uuid in
                Volume(
                    id: id, name: name, kind: isStartup ? .internal : .external, isStartup: isStartup,
                    totalBytes: 1000, availableBytes: 250, uuid: uuid, isRemovable: false, purgeableBytes: 0,
                    driveID: nil)
            }, timestamp: .now)
    }
}

/// Sensors without readings, on a Mac with or without fans.
struct SilentSensors: SensorReading {
    struct Failure: Error {}
    let fanCount: Int
    func inventory() -> SensorInventory { SensorInventory(hasTemperatures: true, fanCount: fanCount) }
    func read(includeAll: Bool) throws -> SensorSnapshot { throw Failure() }
}

/// A Mac whose user saved something 1.7.0 let them save.
enum UserOf170: String, CaseIterable, Sendable {
    /// Everything changed, with CPU and Battery off.
    case changedEverything
    /// The same with every module on.
    case hasEveryModuleOn
    /// The same, but never chose the modules of Combined's dropdown.
    case neverChoseCombinedsModules
    /// Combined still lists a disk and a device that were taken out, and something unreadable.
    case hasLeftoversInCombined
    /// Shows the GPU and nothing else.
    case showsOnlyTheGPU
    /// Hid the cores and never arranged the dropdown.
    case hidTheCores
    /// Arranged CPU's dropdown and shows every section of it.
    case arrangedTheSections
    /// Has values of the wrong type.
    case hasBrokenSettings
    /// Changed nothing.
    case changedNothing

    /// - Parameter all: Every setting of 1.7.0, changed.
    func settings(from all: [String: Any]) -> [String: Any] {
        let everyModuleOn = all.merging(["module.cpu.enabled": true, "module.battery.enabled": true]) { $1 }
        var combinedFollows = everyModuleOn
        combinedFollows["combined.dropdown"] = nil
        switch self {
        case .changedEverything: return all
        case .hasEveryModuleOn: return everyModuleOn
        case .neverChoseCombinedsModules: return combinedFollows
        case .hasLeftoversInCombined:
            combinedFollows["combined.entries"] = [
                "battery.device.gone:value", "disk.volume.GONE:bar", "nonsense", "network:graph", "cpu.gpu:ring",
            ]
            return combinedFollows
        case .showsOnlyTheGPU:
            let others = ["cpu", "memory", "temperature", "fans", "network", "disk", "battery"]
            return Dictionary(uniqueKeysWithValues: others.map { ("item.\($0).enabled", false as Any) })
                .merging(["item.cpu.gpu.enabled": true]) { $1 }
        case .hidTheCores: return ["cpu.showCores": false]
        case .arrangedTheSections:
            return ["dropdown.cpu.sections": ["processes", "loadAverage", "cores", "graph", "gpu", "apps"]]
        case .hasBrokenSettings:
            return [
                "module.cpu.enabled": "banana", "cpu.showCores": "banana",
                "item.cpu.style": 3, "item.cpu.warning.enabled": true, "item.cpu.warning.threshold": "high",
                "menuBar.order": 5, "menuBar.spacers": "spacer", "combined.enabled": "yes",
                "combined.entries": "cpu:graph", "devices.known": "mouse",
            ]
        case .changedNothing: return [:]
        }
    }
}
