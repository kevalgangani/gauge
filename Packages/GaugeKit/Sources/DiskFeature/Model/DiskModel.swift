import GaugeCore
import Observation
import SystemKit
import os

/// Observable disk state shared by the menu bar label and the detail view.
///
/// Each `sample()` reads the I/O counters and then, when due, volumes, both off the main actor.
/// The rates are recorded first, so a slow volume read never delays them; the menu bar's tick
/// doesn't wait for volumes at all. The first activity sample is only a baseline, so `rates`
/// stays `nil` until the second.
///
/// The startup volume is read by itself, or with the list of every volume while that is
/// wanted: the dropdown is open, another volume is watched for the menu bar or Combined, or
/// names are to be learned. A list measures only the volumes that are watched or looked at;
/// the others are listed by name, which touches no disk, and keep the figures read before. A
/// list that doesn't come back, as with a disk that stopped answering, leaves the startup volume
/// read by itself. Either read happens at most every ``volumeRefreshInterval``, never two of a
/// kind at once, and a failed one waits a whole interval. Activity and volumes keep separate
/// statuses: one failing doesn't hide the other.
@MainActor
@Observable
public final class DiskModel {
    /// Shortest interval worth measuring; a snapshot taken sooner after the previous one
    /// (the dropdown's immediate sample right after a tick) is dropped.
    static let minimumInterval: Duration = .milliseconds(250)
    /// How often volumes are re-read, and how long a failed read waits before retrying.
    static let volumeRefreshInterval: Duration = .seconds(30)

    /// Read and write rates over the last interval; `nil` until two samples succeed.
    public private(set) var rates: DiskRates?
    /// Recent rates, oldest first.
    public private(set) var rateHistory: RingBuffer<DiskRates>
    /// Counts stored rates, so history can report each one once.
    @ObservationIgnored public private(set) var sampleStamp = 0
    /// The last volume list, startup first, with purgeable space counted as free. A volume that
    /// was never measured has a total of 0.
    private(set) var readVolumes: [Volume] = []
    /// The startup volume as read, from whichever volume read came last.
    private(set) var readStartupVolume: Volume?
    /// Attached volumes that aren't mounted, from the last full list.
    public private(set) var unmountedVolumes: [UnmountedVolume] = []
    /// Each drive's rates over the last interval, in the order the drives were listed.
    public private(set) var driveRates: [DriveRates] = []
    /// Whether purgeable space counts as free in ``volumes`` and ``startupVolume``.
    public var countsPurgeableAsFree = true
    /// UUIDs of the volumes shown in the menu bar besides the startup volume: while any is
    /// tracked, the full list is read even with the dropdown closed, and each one's used
    /// fraction is kept in ``volumeHistory(uuid:)``.
    public var trackedVolumeIDs: Set<String> = [] {
        didSet {
            if !trackedVolumeIDs.isSubset(of: oldValue) { listIsInvalidated = true }
        }
    }
    /// Called after every volume list is recorded, with the list.
    @ObservationIgnored public var onVolumeList: (@MainActor ([Volume]) -> Void)?
    /// Recent used fractions of each tracked volume, by UUID, oldest first.
    private(set) var volumeHistories: [String: RingBuffer<Double>] = [:]
    /// Recent used fractions of the startup volume, oldest first.
    public private(set) var usedHistory: RingBuffer<Double>
    /// Health of the I/O counters: `.stale` before the first read and after a failed one,
    /// `.unavailable` after repeated failures or if the very first read fails.
    public private(set) var activityStatus: SampleStatus = .stale
    /// Health of the volume reads, by the same rule as ``activityStatus``.
    public private(set) var volumesStatus: SampleStatus = .stale
    /// Whether the dropdown is open. Opening it reads and measures every volume on the next
    /// sample.
    public var isDetailOpen = false {
        didSet {
            if isDetailOpen && !oldValue { listIsInvalidated = true }
        }
    }
    /// Whether a volume list is asked for, though none is shown or looked at. Cleared when a
    /// read takes it up, so one that comes during a read gets a read of its own.
    @ObservationIgnored var wantsVolumeList = false
    /// Whether the list asked for is to measure every volume.
    @ObservationIgnored var wantsEveryCapacity = false
    /// The list read running now.
    @ObservationIgnored var listing: Task<Void, Never>?
    @ObservationIgnored var isReadingStartup = false
    @ObservationIgnored var lastListRead: ContinuousClock.Instant?
    @ObservationIgnored var lastStartupRead: ContinuousClock.Instant?
    @ObservationIgnored var listIsInvalidated = false
    @ObservationIgnored var startupIsInvalidated = false
    /// How long a sample waits for the list before it reads the startup volume by itself.
    @ObservationIgnored let patience: Duration
    /// The volumes ejected or mounted since the list being read started.
    @ObservationIgnored private(set) var departed: Set<String> = []
    /// The volumes the last list measured, and when it came.
    @ObservationIgnored private(set) var measuredIDs: Set<String> = []
    @ObservationIgnored private(set) var listRecordedAt: ContinuousClock.Instant?
    /// How many samples each volume history keeps.
    @ObservationIgnored let historyCapacity: Int
    /// Whether the list in ``volumes`` may not be shown as it is: a mount, unmount or rename
    /// happened while the dropdown was closed.
    private(set) var volumeListIsStale = false

    /// The rates views should display: `nil` when activity is unavailable, so they show "—".
    var displayedRates: DiskRates? { activityStatus == .unavailable ? nil : rates }
    /// The startup volume views should display: `nil` when volumes are unavailable.
    var displayedStartupVolume: Volume? { volumesStatus == .unavailable ? nil : startupVolume }
    /// Loading until the first rates arrive; unavailable only after a failed read.
    var activityLoadState: LoadState { LoadState(status: activityStatus, hasData: displayedRates != nil) }
    /// Loading until the startup volume arrives; unavailable only after a failed read.
    var startupLoadState: LoadState { LoadState(status: volumesStatus, hasData: displayedStartupVolume != nil) }
    /// Loading until a current volume list arrives; unavailable only after a failed read.
    var volumesLoadState: LoadState {
        LoadState(status: volumesStatus, hasData: !volumes.isEmpty && !volumeListIsStale)
    }

    @ObservationIgnored let reader: any DiskReading
    @ObservationIgnored let now: @Sendable () -> ContinuousClock.Instant
    @ObservationIgnored private var previousActivity: DiskActivitySnapshot?
    @ObservationIgnored private var listTimestamp: ContinuousClock.Instant?
    @ObservationIgnored private var startupTimestamp: ContinuousClock.Instant?
    @ObservationIgnored private var activityFailures = FailureCounter()
    @ObservationIgnored private var volumesFailures = FailureCounter()
    @ObservationIgnored private let logger = Log.logger(category: "disk")

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the
    /// graphs. `now` decides when volumes are due and `patience` how long a sample waits for
    /// the list; replace them only in tests.
    public init(
        reader: any DiskReading, historyCapacity: Int = 600,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }, patience: Duration = .seconds(1)
    ) {
        self.patience = patience
        self.reader = reader
        self.now = now
        self.historyCapacity = historyCapacity
        rateHistory = RingBuffer(capacity: historyCapacity)
        usedHistory = RingBuffer(capacity: historyCapacity)
    }

    /// Whether volumes should be read now: on the first sample, when invalidated, and
    /// otherwise ``volumeRefreshInterval`` after the last read started.
    static func volumesAreDue(
        lastRead: ContinuousClock.Instant?, now: ContinuousClock.Instant, invalidated: Bool
    ) -> Bool {
        guard let lastRead else { return true }
        return invalidated || now - lastRead >= volumeRefreshInterval
    }

    /// Forgets the previous activity snapshot and rates, so the next sample is only a new
    /// baseline, and re-reads volumes on it. Call it when sampling resumes after a pause.
    public func reset() {
        previousActivity = nil
        rates = nil
        driveRates = []
        activityFailures = FailureCounter()
        invalidateVolumes()
    }

    /// Forgets the previous activity read, so the next one is only a new baseline. The
    /// rates shown stay until the one after.
    public func resetBaseline() {
        previousActivity = nil
    }

    /// Re-reads volumes on the next sample.
    public func invalidateVolumes() {
        listIsInvalidated = true
        startupIsInvalidated = true
    }

    /// Lists every volume on the next sample, and again until that works.
    func listVolumesOnNextSample() {
        wantsVolumeList = true
        listIsInvalidated = true
    }

    /// Records that a volume mounted, unmounted or was renamed: re-read the list on the
    /// next sample while the dropdown is open; otherwise only mark it stale, so the next
    /// open shows it loading rather than out of date.
    public func volumesDidChange() {
        if readsFullList {
            listIsInvalidated = true
        } else {
            volumeListIsStale = true
        }
    }

    /// Keeps how full the volumes are now.
    func recordHistories() {
        if let used = displayedStartupVolume?.usedFraction {
            usedHistory.append(used)
        }
        recordTrackedHistory()
    }

    /// Appends the used fraction of each tracked volume that is listed to its history, and
    /// forgets the histories of volumes no longer tracked.
    private func recordTrackedHistory() {
        volumeHistories = volumeHistories.filter { trackedVolumeIDs.contains($0.key) }
        for id in trackedVolumeIDs {
            guard let used = freshVolume(uuid: id)?.usedFraction else { continue }
            volumeHistories[id, default: RingBuffer(capacity: historyCapacity)].append(used)
        }
    }

    /// Runs the (blocking) counter read on a background thread.
    nonisolated static func readActivity(from reader: any DiskReading) async
        -> Result<DiskActivitySnapshot, any Error>
    {
        await Task.detached(priority: .utility) { Result { try reader.readActivity() } }.value
    }

    func recordActivity(_ result: Result<DiskActivitySnapshot, any Error>) {
        switch result {
        case .success(let snapshot):
            setActivityStatus(activityFailures.success(), error: nil)
            if let previousActivity {
                // Out of order, or too soon after the previous read to measure: keep the old baseline.
                guard snapshot.timestamp - previousActivity.timestamp >= Self.minimumInterval else { return }
                driveRates = DiskFeature.driveRates(from: previousActivity, to: snapshot)
                if let rates = diskRates(from: previousActivity, to: snapshot) {
                    self.rates = rates
                    rateHistory.append(rates)
                    sampleStamp += 1
                }
            }
            previousActivity = snapshot
        case .failure(let error):
            setActivityStatus(activityFailures.failure(hasValue: previousActivity != nil), error: error)
        }
    }

    /// The volumes `departed` before a list started are in it as they are now.
    func confirm(departed ids: Set<String>) {
        departed.subtract(ids)
    }

    /// Records a list, or says why there is none.
    func recordList(_ result: Result<VolumesSnapshot, any Error>) {
        switch result {
        case .success(let snapshot):
            setVolumesStatus(volumesFailures.success(), error: nil)
            // A read that finished after a newer one must not overwrite it.
            if let listTimestamp, snapshot.timestamp < listTimestamp { return }
            listTimestamp = snapshot.timestamp
            record(startup: snapshot)
            readVolumes = snapshot.volumes.map(keepingFigures).filter { !departed.contains($0.id) }
            unmountedVolumes = snapshot.unmounted.filter { !departed.contains($0.id) }
            measuredIDs = Set(snapshot.volumes.filter(\.isMeasured).map(\.id))
            listRecordedAt = now()
            volumeListIsStale = false
            onVolumeList?(readVolumes)
        case .failure(let error):
            recordVolumesFailure(error)
        }
    }

    /// `volume` with the figures read before, when this list has only its name.
    private func keepingFigures(_ volume: Volume) -> Volume {
        guard !volume.isMeasured,
            let known = readVolumes.first(where: { $0.isMeasured && $0.id == volume.id && $0.uuid == volume.uuid })
        else { return volume }
        return Volume(
            id: volume.id, name: volume.name, kind: known.kind, isStartup: volume.isStartup,
            totalBytes: known.totalBytes, availableBytes: known.availableBytes, uuid: volume.uuid,
            isRemovable: known.isRemovable, purgeableBytes: known.purgeableBytes,
            driveID: volume.driveID ?? known.driveID)
    }

    /// Takes the volumes `ids` out of the lists, when one was ejected or mounted. A list that
    /// was already being read doesn't bring them back.
    func unlist(_ ids: Set<String>) {
        departed.formUnion(ids)
        readVolumes.removeAll { ids.contains($0.id) }
        unmountedVolumes.removeAll { ids.contains($0.id) }
    }

    /// Records a read of the startup volume alone.
    func recordStartup(_ result: Result<VolumesSnapshot, any Error>) {
        switch result {
        case .success(let snapshot):
            setVolumesStatus(volumesFailures.success(), error: nil)
            record(startup: snapshot)
        case .failure(let error):
            recordVolumesFailure(error)
        }
    }

    private func record(startup snapshot: VolumesSnapshot) {
        if let startupTimestamp, snapshot.timestamp < startupTimestamp { return }
        startupTimestamp = snapshot.timestamp
        readStartupVolume = snapshot.volumes.first(where: \.isStartup)
    }

    /// No retry until the next interval: the read already counts as this one's attempt.
    private func recordVolumesFailure(_ error: any Error) {
        setVolumesStatus(volumesFailures.failure(hasValue: startupTimestamp != nil), error: error)
    }

    /// Updates the activity status, logging only when it changes.
    private func setActivityStatus(_ status: SampleStatus, error: (any Error)?) {
        guard status != activityStatus else { return }
        activityStatus = status
        log(subject: "Disk activity", status: status, error: error)
    }

    /// Updates the volumes status, logging only when it changes.
    private func setVolumesStatus(_ status: SampleStatus, error: (any Error)?) {
        guard status != volumesStatus else { return }
        volumesStatus = status
        log(subject: "Volumes", status: status, error: error)
    }

    private func log(subject: String, status: SampleStatus, error: (any Error)?) {
        if let error {
            logger.error(
                """
                \(subject, privacy: .public) read failed, now \(String(describing: status), privacy: .public): \
                \(String(describing: error), privacy: .public)
                """
            )
        } else {
            logger.info("\(subject, privacy: .public) readings available")
        }
    }
}
