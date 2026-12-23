import GaugeCore
import Observation
import SystemKit
import os

/// Observable disk state shared by the menu bar label and the detail view.
///
/// Each `sample()` reads the I/O counters and, when due, volumes, both off the main actor
/// and concurrently, so a slow volume read never delays the rates. The first activity
/// sample is only a baseline, so `rates` stays `nil` until the second.
///
/// Volumes follow the dropdown: while it is closed only the startup volume is read (the
/// menu bar shows it, and the feature runs only while its item is shown); the full list
/// is read only while it is open. Either read happens at most every
/// ``volumeRefreshInterval``, never while another is still running, and a failed read
/// waits a whole interval before retrying. Activity and volumes keep separate statuses:
/// one failing doesn't hide the other.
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
    /// The full volume list, startup first, as read (purgeable space counted as free); read
    /// only while the dropdown is open or a volume other than the startup one is tracked.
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
            if !trackedVolumeIDs.isSubset(of: oldValue) { volumesInvalidated = true }
        }
    }
    /// Called after every full volume list is recorded, with the list.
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
    /// Whether the dropdown is open. Opening it reads the full volume list on the next sample.
    public var isDetailOpen = false {
        didSet {
            if isDetailOpen && !oldValue { volumesInvalidated = true }
        }
    }
    /// Whether the next read should list every volume, though none is shown or looked at.
    private(set) var wantsVolumeList = false
    /// Whether a volume read is running; no other starts until it finishes.
    private(set) var isReadingVolumes = false
    /// How many samples each volume history keeps.
    @ObservationIgnored let historyCapacity: Int
    /// Whether a mount, unmount or rename happened while the dropdown was closed, so the
    /// list in ``volumes`` may be out of date until the next full read.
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

    @ObservationIgnored private let reader: any DiskReading
    @ObservationIgnored private let now: @Sendable () -> ContinuousClock.Instant
    @ObservationIgnored private var previousActivity: DiskActivitySnapshot?
    @ObservationIgnored private var volumesTimestamp: ContinuousClock.Instant?
    @ObservationIgnored private var lastVolumesRead: ContinuousClock.Instant?
    @ObservationIgnored private var volumesInvalidated = false
    @ObservationIgnored private var activityFailures = FailureCounter()
    @ObservationIgnored private var volumesFailures = FailureCounter()
    @ObservationIgnored private let logger = Log.logger(category: "disk")

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the
    /// graphs. `now` decides when volumes are due; replace it only in tests.
    public init(
        reader: any DiskReading, historyCapacity: Int = 600,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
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
        volumesInvalidated = true
    }

    /// Forgets the previous activity read, so the next one is only a new baseline. The
    /// rates shown stay until the one after.
    public func resetBaseline() {
        previousActivity = nil
    }

    /// Re-reads volumes on the next sample.
    public func invalidateVolumes() {
        volumesInvalidated = true
    }

    /// Lists every volume on the next sample, and again until that works.
    func listVolumesOnNextSample() {
        wantsVolumeList = true
        volumesInvalidated = true
    }

    /// Records that a volume mounted, unmounted or was renamed: re-read the list on the
    /// next sample while the dropdown is open; otherwise only mark it stale, so the next
    /// open shows it loading rather than out of date.
    public func volumesDidChange() {
        if readsFullList {
            volumesInvalidated = true
        } else {
            volumeListIsStale = true
        }
    }

    /// Takes one sample and updates the published state.
    public func sample() async {
        let volumeRead = startVolumeReadIfDue()
        async let activityResult = Self.readActivity(from: reader)
        async let volumesResult = Self.readVolumes(from: reader, fullList: volumeRead)
        recordActivity(await activityResult)
        if let fullList = volumeRead, let result = await volumesResult {
            isReadingVolumes = false
            recordVolumes(result, fullList: fullList)
        }
        if let used = displayedStartupVolume?.usedFraction {
            usedHistory.append(used)
        }
        recordTrackedHistory()
    }

    /// Reads the full volume list now, unless a read is running, for the Settings page
    /// (the feature may not be running). It counts as the latest volume read.
    public func refreshVolumeList() async {
        guard !isReadingVolumes else { return }
        isReadingVolumes = true
        lastVolumesRead = now()
        volumesInvalidated = false
        let result = await Self.readVolumes(from: reader, fullList: true)
        isReadingVolumes = false
        if let result { recordVolumes(result, fullList: true) }
    }

    /// Appends the used fraction of each tracked volume that is listed to its history, and
    /// forgets the histories of volumes no longer tracked.
    private func recordTrackedHistory() {
        volumeHistories = volumeHistories.filter { trackedVolumeIDs.contains($0.key) }
        for id in trackedVolumeIDs {
            guard let used = volume(uuid: id)?.usedFraction else { continue }
            volumeHistories[id, default: RingBuffer(capacity: historyCapacity)].append(used)
        }
    }

    /// Claims the next volume read when one is due and none is running. Returns whether
    /// to read the full list (`true`) or the startup volume (`false`), or `nil` for no read.
    private func startVolumeReadIfDue() -> Bool? {
        let time = now()
        guard !isReadingVolumes,
            Self.volumesAreDue(lastRead: lastVolumesRead, now: time, invalidated: volumesInvalidated)
        else { return nil }
        isReadingVolumes = true
        lastVolumesRead = time
        volumesInvalidated = false
        return readsFullList
    }

    /// Runs the (blocking) counter read on a background thread.
    private nonisolated static func readActivity(from reader: any DiskReading) async
        -> Result<DiskActivitySnapshot, any Error>
    {
        await Task.detached(priority: .utility) { Result { try reader.readActivity() } }.value
    }

    /// Runs the (possibly slow) volume read on a background thread: the full list, the
    /// startup volume, or nothing when `fullList` is `nil`.
    private nonisolated static func readVolumes(from reader: any DiskReading, fullList: Bool?) async
        -> Result<VolumesSnapshot, any Error>?
    {
        guard let fullList else { return nil }
        return await Task.detached(priority: .utility) {
            Result { try fullList ? reader.readVolumes() : reader.readStartupVolume() }
        }.value
    }

    private func recordActivity(_ result: Result<DiskActivitySnapshot, any Error>) {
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

    func recordVolumes(_ result: Result<VolumesSnapshot, any Error>, fullList: Bool) {
        switch result {
        case .success(let snapshot):
            setVolumesStatus(volumesFailures.success(), error: nil)
            // A read that finished after a newer one must not overwrite it.
            if let volumesTimestamp, snapshot.timestamp < volumesTimestamp { return }
            volumesTimestamp = snapshot.timestamp
            readStartupVolume = snapshot.volumes.first(where: \.isStartup)
            if fullList {
                readVolumes = snapshot.volumes
                unmountedVolumes = snapshot.unmounted
                volumeListIsStale = false
                wantsVolumeList = false
                onVolumeList?(snapshot.volumes)
            }
        case .failure(let error):
            // No retry until the next interval: `lastVolumesRead` already marks this attempt.
            setVolumesStatus(volumesFailures.failure(hasValue: volumesTimestamp != nil), error: error)
        }
    }

    /// Updates the activity status, logging only when it changes.
    private func setActivityStatus(_ status: SampleStatus, error: (any Error)?) {
        guard status != activityStatus else { return }
        activityStatus = status
        log(area: "Disk activity", status: status, error: error)
    }

    /// Updates the volumes status, logging only when it changes.
    private func setVolumesStatus(_ status: SampleStatus, error: (any Error)?) {
        guard status != volumesStatus else { return }
        volumesStatus = status
        log(area: "Volumes", status: status, error: error)
    }

    private func log(area: String, status: SampleStatus, error: (any Error)?) {
        if let error {
            logger.error(
                """
                \(area, privacy: .public) read failed, now \(String(describing: status), privacy: .public): \
                \(String(describing: error), privacy: .public)
                """
            )
        } else {
            logger.info("\(area, privacy: .public) readings available")
        }
    }
}
