import GaugeCore
import Observation
import SystemKit

/// The processes moving the most network data, sampled only while the dropdown is open.
///
/// ``open()`` starts a loop: one `nettop` sample off the main actor (about a second), a
/// short ``pause``, and again, until ``close()``, which cancels the sample in flight. At
/// most one sample runs at a time: reopened while a cancelled one is still ending, the loop
/// waits for it first. A failed sample keeps the last list and marks it stale; repeated
/// failures mark it unavailable.
@MainActor
@Observable
final class NetworkProcessModel {
    /// How many rows the tile lists.
    static let limit = 5
    /// Failed samples in a row after which the list is unavailable.
    static let failuresUntilUnavailable = 2

    /// The busiest apps or processes, busiest first; `nil` until the first sample.
    private(set) var processes: [ProcessListRow<TrafficRates>]?
    /// Whether `processes` has one row per app, its helpers added in, or one per process.
    /// A change applies to the last sample at once.
    @ObservationIgnored var groupsProcesses = true {
        didSet {
            if groupsProcesses != oldValue { listTop() }
        }
    }
    /// Whether the last samples worked.
    private(set) var status: SampleStatus = .stale

    @ObservationIgnored private let reader: any NetworkProcessReading
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// The sample in flight, if any, kept so the next loop can wait for it to end.
    @ObservationIgnored private var run: Task<Result<ProcessTrafficSample, any Error>, Never>?
    /// The last sample that worked.
    @ObservationIgnored private var latest: ProcessTrafficSample?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private let failureLog = FailureTransitionLog(category: "network", subject: "Network processes")

    init(reader: any NetworkProcessReading, pause: Duration = .seconds(1)) {
        self.reader = reader
        self.pause = pause
    }

    /// Whether it stops after one list, which is kept.
    @ObservationIgnored private var readsOnce = false
    /// Whether that one list is here.
    @ObservationIgnored private var holdsList = false

    /// Whether samples are being taken.
    var isSampling: Bool { loop != nil }

    /// Starts sampling until ``close()``; with `once`, until there is a list.
    func open(once: Bool = false) {
        readsOnce = once
        if !once { holdsList = false }
        guard loop == nil, !holdsList else { return }
        loop = Task { [weak self] in
            await self?.sampleUntilCancelled()
        }
    }

    /// Samples, pauses and samples again until the loop is cancelled.
    private func sampleUntilCancelled() async {
        while !Task.isCancelled {
            // A sample cancelled by an earlier close may still be ending; never run two.
            if let previous = run { _ = await previous.value }
            guard !Task.isCancelled else { return }
            let current = Task.detached(priority: .utility) { [reader] () -> Result<ProcessTrafficSample, any Error> in
                do {
                    let processes = try await reader.read()
                    return .success(ProcessTrafficSample(processes: processes, owners: reader.owners()))
                } catch {
                    return .failure(error)
                }
            }
            run = current
            let result = await withTaskCancellationHandler {
                await current.value
            } onCancel: {
                current.cancel()
            }
            if run == current { run = nil }
            guard !Task.isCancelled else { return }
            record(result)
            if readsOnce, case .success = result {
                holdsList = true
                loop = nil
                return
            }
            try? await Task.sleep(for: pause)
        }
    }

    /// Stops sampling, cancelling the sample in flight. The last list stays for the next open.
    func close() {
        loop?.cancel()
        loop = nil
    }

    /// Lets the next ``open(once:)`` read a new list; the kept one stays until it is here.
    func readAgain() {
        holdsList = false
    }

    private func listTop() {
        processes = latest?.top(limit: Self.limit, groupsByApp: groupsProcesses)
    }

    private func record(_ result: Result<ProcessTrafficSample, any Error>) {
        switch result {
        case .success(let sample):
            failures = 0
            failureLog.recordSuccess()
            latest = sample
            listTop()
            status = .ok
        case .failure(let error):
            failures += 1
            failureLog.recordFailure(error)
            status = failures >= Self.failuresUntilUnavailable || processes == nil ? .unavailable : .stale
        }
    }
}
