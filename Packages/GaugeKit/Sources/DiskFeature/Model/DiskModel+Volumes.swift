import GaugeCore

extension DiskModel {
    /// The last volume list, startup first, with purgeable space counted as the options say. A
    /// volume nobody watched or looked at when it was read has a total of 0.
    public var volumes: [Volume] { readVolumes.map { $0.countingPurgeable(countsPurgeableAsFree) } }

    /// The startup volume, with purgeable space counted as the options say.
    public var startupVolume: Volume? { readStartupVolume?.countingPurgeable(countsPurgeableAsFree) }

    /// Whether a volume list is wanted: while the dropdown is open, another volume is tracked
    /// for the menu bar or Combined, or a list is asked for.
    var readsFullList: Bool { isDetailOpen || wantsVolumeList || !trackedVolumeIDs.isEmpty }

    /// The listed volume with `uuid`, as views should display it: `nil` when it isn't
    /// mounted (not in the last full list) or volumes are unavailable.
    func volume(uuid: String) -> Volume? {
        guard volumesStatus != .unavailable else { return nil }
        return volumes.first { $0.uuid == uuid }
    }

    /// Recent used fractions of the tracked volume with `uuid`, oldest first.
    func volumeHistory(uuid: String) -> [Double] {
        volumeHistories[uuid]?.elements ?? []
    }
}
