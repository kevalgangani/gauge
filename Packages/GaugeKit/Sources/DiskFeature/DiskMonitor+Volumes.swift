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

    /// One item per known volume, in name order, present while the volume is mounted.
    var volumeItems: [MenuBarItem] {
        choices.knownIDs.map { uuid in
            volumeItem(uuid: uuid, name: model.volume(uuid: uuid)?.name ?? choices.name(uuid) ?? uuid)
        }
    }

    /// Only a shown volume has a warning, so Alerts lists a limit for those and no others.
    private func volumeItem(uuid: String, name: String) -> MenuBarItem {
        let title = LocalizedStringResource.verbatim(name)
        let isWatched = choices.isWatched(uuid)
        let volume = model.volume(uuid: uuid)
        let isImage = volume.map { $0.kind == .diskImage } ?? choices.isImage(uuid)
        return MenuBarItem(
            id: VolumeChoices.itemID(uuid), title: title, caption: title,
            summary: LocalizedStringResource("How full \(name) is.", bundle: .diskFeature),
            symbolName: "gauge.disk.volume", tint: .gray, defaultEnabled: false,
            // Nobody can free space on a disk image, so it never turns red.
            warningRule: isWatched && !isImage ? Self.usedWarningRule : nil,
            formatThreshold: { Formatters.percent($0) }, isPresent: volume != nil,
            isWatched: isWatched,
            // As 1.7.0: not every disk ever seen.
            isOfferedToAdd: volume != nil || isWatched,
            reading: { [model, preferences] in
                Self.volumeReading(model, uuid: uuid, shows: preferences.menuBarValue, isWatched: isWatched)
            })
    }

    /// The reading of the volume with `uuid`, with its history. One that isn't watched is read
    /// only when somebody looks, so it has a value only while that is fresh.
    static func volumeReading(
        _ model: DiskModel, uuid: String, shows value: DiskMenuBarValue = .used, isWatched: Bool = false
    ) -> MenuBarReading {
        let volume = isWatched ? model.volume(uuid: uuid) : model.freshVolume(uuid: uuid)
        return reading(of: volume, history: model.volumeHistory(uuid: uuid), shows: value)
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

    /// What the volume items are made of now.
    func volumeItemsState() -> VolumeItemsState {
        VolumeItemsState(
            names: preferences.knownVolumes, present: Set(model.volumes.compactMap(\.uuid)),
            watched: Set(choices.watchedIDs))
    }

    /// Tells the app when the volume items changed since it was last told.
    func reportItemChanges() {
        let state = volumeItemsState()
        guard state != reportedItems else { return }
        reportedItems = state
        onItemsChange?()
    }

    /// Remembers the listed volumes' names, and tells the app what changed.
    func volumesListed(_ volumes: [Volume]) {
        choices.remember(volumes)
        actions.volumesListed()
        reportItemChanges()
    }
}

/// What decides the volume items: the names known, and which of them are mounted and shown.
struct VolumeItemsState: Equatable {
    let names: [String: String]
    let present: Set<String>
    let watched: Set<String>
}
