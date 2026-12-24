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

    /// ``volume(uuid:)`` while its figures are fresh: measured by the last list, which is no
    /// older than two of its intervals. Figures kept from before are not.
    func freshVolume(uuid: String) -> Volume? {
        guard let volume = volume(uuid: uuid), measuredIDs.contains(volume.id), let listRecordedAt,
            now() - listRecordedAt <= Self.volumeRefreshInterval * 2
        else { return nil }
        return volume
    }

    /// Recent used fractions of the tracked volume with `uuid`, oldest first.
    func volumeHistory(uuid: String) -> [Double] {
        volumeHistories[uuid]?.elements ?? []
    }
}
