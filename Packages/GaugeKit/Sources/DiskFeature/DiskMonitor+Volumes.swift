import GaugeCore
import GaugeUI
import SwiftUI

extension DiskMonitor {
    /// The warning rule of the startup item and of every volume item. Fullness changes slowly,
    /// so one point is enough to outlast temporary files, and freeing a few gigabytes on
    /// purpose still clears the warning.
    static let usedWarningRule = WarningRule(
        comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
        margin: 0.01)

    /// One item per chosen volume, in name order, present while the volume is mounted.
    var volumeItems: [MenuBarItem] {
        choices.chosenIDs.map { uuid in
            volumeItem(uuid: uuid, name: model.volume(uuid: uuid)?.name ?? choices.name(uuid) ?? uuid)
        }
    }

    private func volumeItem(uuid: String, name: String) -> MenuBarItem {
        let title = LocalizedStringResource.verbatim(name)
        return MenuBarItem(
            id: VolumeChoices.itemID(uuid), title: title, caption: title,
            summary: LocalizedStringResource("How full \(name) is.", bundle: .diskFeature),
            symbolName: "gauge.disk.volume", tint: .gray, defaultEnabled: false, warningRule: Self.usedWarningRule,
            formatThreshold: { Formatters.percent($0) }, isPresent: model.volume(uuid: uuid) != nil,
            reading: { [model, preferences] in
                Self.volumeReading(model, uuid: uuid, shows: preferences.menuBarValue)
            })
    }

    /// The reading of the volume with `uuid`, with its history.
    static func volumeReading(
        _ model: DiskModel, uuid: String, shows value: DiskMenuBarValue = .used
    ) -> MenuBarReading {
        reading(of: model.volume(uuid: uuid), history: model.volumeHistory(uuid: uuid), shows: value)
    }

    /// The reading of `volume`: its used percent or free space as text. The meter, `history`
    /// and the warning are always the used fraction. Purgeable space is counted in the free
    /// space as the volume already counts it (see `DiskPreferences.countsPurgeableAsFree`).
    static func reading(of volume: Volume?, history: [Double], shows value: DiskMenuBarValue) -> MenuBarReading {
        let used = volume?.usedFraction
        var reading = MenuBarReading(
            valueText: used.map { Formatters.percent($0) }, fraction: used, history: history, historyRange: 0...1,
            warningValue: used, reservedValueTexts: [Formatters.percent(1)])
        guard value == .free else { return reading }
        // Without a total the free space isn't known either: the item shows "—".
        let known = used == nil ? nil : volume
        let free = known.map { FreeSpaceFormat.text($0.availableBytes) }
        reading.valueText = free
        reading.spokenValue = free.map { String(localized: "\($0) free", bundle: .module) }
        reading.reservedValueTexts = FreeSpaceFormat.steadyWidthTexts(totalBytes: known?.totalBytes)
        return reading
    }

    /// "Disks in the Menu Bar", below the Disk item's options.
    public func settingsSections(for itemID: String) -> AnyView? {
        guard itemID == VolumeChoices.startupItemID else { return nil }
        return AnyView(DiskVolumesSettingsSection(model: model, choices: choices))
    }

    /// The names of the chosen volumes that are mounted, by UUID.
    func presentChosenVolumes() -> [String: String] {
        var present: [String: String] = [:]
        for uuid in choices.chosenIDs {
            if let volume = model.volume(uuid: uuid) { present[uuid] = volume.name }
        }
        return present
    }

    /// Tracks the chosen volumes and tells the app its items changed.
    func choicesDidChange() {
        model.trackedVolumeIDs = Set(choices.chosenIDs)
        presentVolumes = presentChosenVolumes()
        onItemsChange?()
    }

    /// Remembers the listed volumes' names, and tells the app when a chosen volume mounted,
    /// unmounted or was renamed.
    func volumesListed(_ volumes: [Volume]) {
        choices.remember(volumes)
        actions.volumesListed()
        let present = presentChosenVolumes()
        guard present != presentVolumes else { return }
        presentVolumes = present
        onItemsChange?()
    }
}
