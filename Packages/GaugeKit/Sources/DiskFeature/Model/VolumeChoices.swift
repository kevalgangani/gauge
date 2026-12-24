import Foundation
import GaugeCore

/// The volumes seen, by the UUID that names each one's menu bar item, and which are shown.
///
/// The startup volume's item is the feature's `disk` item; every other volume with a UUID has
/// one of its own, `disk.volume.<uuid>`, off until it is added. Names are remembered in
/// ``DiskPreferences/knownVolumes``, like Bluetooth's known devices, so a volume keeps its item
/// and its name while it isn't mounted.
@MainActor
final class VolumeChoices {
    /// The most volumes remembered at once. Past it, volumes that are neither mounted nor
    /// shown are forgotten, so the saved list can't grow for good.
    static let maxRemembered = 32
    private static let itemPrefix = "disk.volume."

    private let settings: SettingsStore
    private let preferences: DiskPreferences

    init(settings: SettingsStore, preferences: DiskPreferences) {
        self.settings = settings
        self.preferences = preferences
    }

    /// The menu bar item id of the volume with `uuid`.
    static func itemID(_ uuid: String) -> String { itemPrefix + uuid }

    /// The volume UUID in a volume item's id; `nil` for any other id.
    static func uuid(fromItemID itemID: String) -> String? {
        itemID.hasPrefix(itemPrefix) ? String(itemID.dropFirst(itemPrefix.count)) : nil
    }

    /// UUIDs of the known volumes, sorted by name.
    var knownIDs: [String] {
        preferences.knownVolumes
            .sorted { lhs, rhs in
                let order = lhs.value.localizedStandardCompare(rhs.value)
                return order == .orderedSame ? lhs.key < rhs.key : order == .orderedAscending
            }
            .map(\.key)
    }

    /// UUIDs of the volumes shown in the menu bar or read in Combined, sorted by name: they are
    /// read while the dropdown is closed, and their alerts apply.
    var watchedIDs: [String] { knownIDs.filter(isWatched) }

    /// Whether the volume with `uuid` is shown in the menu bar or read in Combined.
    func isWatched(_ uuid: String) -> Bool {
        let itemID = Self.itemID(uuid)
        return settings.isEnabled(itemID: itemID, default: false)
            || (settings.isCombinedEnabled && settings.combinedEntries.contains { $0.templateID == itemID })
    }

    /// The remembered name of the volume with `uuid`.
    func name(_ uuid: String) -> String? { preferences.knownVolumes[uuid] }

    /// Saves the name of every listed volume with a UUID (not the startup volume, whose item
    /// is `disk`), and forgets the oldest-sorting unused ones past ``maxRemembered``.
    /// Returns whether a name was added or changed.
    @discardableResult
    func remember(_ volumes: [Volume]) -> Bool {
        let saved = preferences.knownVolumes
        var known = saved
        for volume in volumes where !volume.isStartup {
            if let uuid = volume.uuid { known[uuid] = volume.name }
        }
        let renamed = known.contains { saved[$0.key] != $0.value }
        let excess = known.count - Self.maxRemembered
        if excess > 0 {
            let listed = Set(volumes.compactMap(\.uuid))
            let unused = known.keys.filter { !listed.contains($0) && !isWatched($0) }.sorted()
            for uuid in unused.prefix(excess) { known[uuid] = nil }
        }
        if known != saved { preferences.knownVolumes = known }
        rememberImages(volumes, among: known)
        return renamed
    }

    /// Whether the volume with `uuid` was a disk image when last listed.
    func isImage(_ uuid: String) -> Bool { preferences.knownImages.contains(uuid) }

    /// Saves which of the `known` volumes are disk images, from the `listed` ones and, for the
    /// others, from before.
    private func rememberImages(_ listed: [Volume], among known: [String: String]) {
        var images = Set(preferences.knownImages)
        for volume in listed {
            guard let uuid = volume.uuid else { continue }
            if volume.kind == .diskImage { images.insert(uuid) } else { images.remove(uuid) }
        }
        let kept = images.filter { known[$0] != nil }.sorted()
        if kept != preferences.knownImages { preferences.knownImages = kept }
    }
}
