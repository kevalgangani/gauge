import GaugeTestSupport
import SystemKit
import os

@testable import BatteryFeature

/// A reader that returns scripted snapshots in order, then keeps failing. While held, a read
/// that has started doesn't return.
final class FakeEnergyReader: EnergyReading {
    private struct State {
        var script: [EnergySnapshot?]
        var reads = 0
        var isHeld = false
    }

    private let state: OSAllocatedUnfairLock<State>

    /// - Parameter script: What each read returns; `nil` for one that fails.
    init(_ script: [EnergySnapshot?] = []) {
        state = OSAllocatedUnfairLock(initialState: State(script: script))
    }

    /// How many reads have been started.
    var readCount: Int { state.withLock { $0.reads } }

    /// Keeps reads from returning while true.
    var isHeld: Bool {
        get { state.withLock { $0.isHeld } }
        set { state.withLock { $0.isHeld = newValue } }
    }

    func read() throws -> EnergySnapshot {
        let next = state.withLock { state -> EnergySnapshot? in
            state.reads += 1
            return state.script.isEmpty ? nil : state.script.removeFirst()
        }
        while isHeld { usleep(1_000) }
        guard let next else { throw ReadFailure() }
        return next
    }
}

/// The instant fake readings are timed from.
private let origin = ContinuousClock.now

/// A reading `seconds` after the first, of processes that have used so many joules.
func energySnapshot(at seconds: Double, _ joules: [Int32: Double], owners: ProcessOwners = .none) -> EnergySnapshot {
    EnergySnapshot(
        processes: joules.sorted { $0.key < $1.key }.map { energy($0.key, joules: $0.value) }, owners: owners,
        timestamp: origin + .seconds(seconds))
}

/// Process `pid`, named "p<pid>", having used `joules`.
func energy(_ pid: Int32, startedAt: UInt64 = 1, joules: Double) -> ProcessEnergy {
    ProcessEnergy(pid: pid, startedAt: startedAt, name: "p\(pid)", nanojoules: UInt64(joules * 1_000_000_000))
}
