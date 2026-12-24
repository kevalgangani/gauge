import GaugeCore

extension DiskModel {
    /// Whether a volume read is running.
    var isReadingVolumes: Bool { listing != nil || isReadingStartup }

    /// Takes one sample and updates the published state.
    public func sample() async {
        await sampleActivity()
        await readVolumesIfDue()
        recordHistories()
    }

    /// Reads the I/O counters alone and records the rates.
    func sampleActivity() async {
        recordActivity(await Self.readActivity(from: reader))
    }

    /// Reads and measures every volume now, for the Settings page (the feature may not be
    /// running) and after an eject or a mount.
    public func refreshVolumeList() async {
        await listVolumes(measuringAll: true)
    }

    /// ``refreshVolumeList()``, but waiting no longer than ``patience``: false when the list
    /// isn't back by then, as with a disk that doesn't answer.
    func refreshVolumeListWithinPatience() async -> Bool {
        wantsVolumeList = true
        wantsEveryCapacity = true
        return await finishes(startListing())
    }

    /// Lists the volumes now, or after the list being read, and waits for it.
    func listVolumes(measuringAll: Bool) async {
        wantsVolumeList = true
        if measuringAll { wantsEveryCapacity = true }
        await startListing().value
    }

    /// Reads the volumes that are due.
    func readVolumesIfDue() async {
        if readsFullList, listing == nil, isDue(lastListRead, invalidated: listIsInvalidated) {
            // The list has the startup volume in it.
            lastStartupRead = now()
            startupIsInvalidated = false
            if await finishes(startListing()) { return }
            // It is stuck, on a disk that doesn't answer: the startup volume is read by itself.
            lastStartupRead = nil
        }
        await readStartupIfDue()
    }

    private func readStartupIfDue() async {
        guard !isReadingStartup, isDue(lastStartupRead, invalidated: startupIsInvalidated) else { return }
        isReadingStartup = true
        lastStartupRead = now()
        startupIsInvalidated = false
        let reader = reader
        let result = await Task.detached(priority: .utility) { Result { try reader.readStartupVolume() } }.value
        isReadingStartup = false
        recordStartup(result)
    }

    private func isDue(_ lastRead: ContinuousClock.Instant?, invalidated: Bool) -> Bool {
        Self.volumesAreDue(lastRead: lastRead, now: now(), invalidated: invalidated)
    }

    private func startListing() -> Task<Void, Never> {
        if let listing { return listing }
        let task = Task {
            await readLists()
            listing = nil
        }
        listing = task
        return task
    }

    /// Reads lists until none is asked for that the last one didn't cover.
    private func readLists() async {
        repeat {
            // Nil measures every volume.
            let measured = wantsEveryCapacity || isDetailOpen ? nil : trackedVolumeIDs
            wantsVolumeList = false
            wantsEveryCapacity = false
            listIsInvalidated = false
            lastListRead = now()
            let reader = reader
            let gone = departed
            let result = await Task.detached(priority: .utility) {
                Result { try reader.readVolumes(measuring: measured) }
            }.value
            if case .success = result { confirm(departed: gone) }
            recordList(result)
            if case .failure = result {
                // Still wanted, after the interval.
                wantsVolumeList = true
                return
            }
        } while wantsVolumeList
    }

    /// Whether `task` is done within ``patience``.
    private func finishes(_ task: Task<Void, Never>) async -> Bool {
        let patience = patience
        return await withCheckedContinuation { continuation in
            let first = FirstAnswer(continuation)
            let timer = Task {
                try? await Task.sleep(for: patience)
                first.give(false)
            }
            Task {
                await task.value
                timer.cancel()
                first.give(true)
            }
        }
    }
}

/// Resumes a continuation with whichever answer comes first.
@MainActor
private final class FirstAnswer {
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func give(_ answer: Bool) {
        continuation?.resume(returning: answer)
        continuation = nil
    }
}
