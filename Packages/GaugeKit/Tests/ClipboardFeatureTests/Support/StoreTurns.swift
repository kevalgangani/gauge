import Foundation
import os

/// Lets only so many tests have a store at the same time.
///
/// A store that a test holds blocks a thread. Swift has one for each processor and shares them among all that runs, so
/// with one held store for each, nothing would go on, also not what is to let them go.
final class StoreTurns: Sendable {
    static let shared = StoreTurns(count: (ProcessInfo.processInfo.activeProcessorCount + 1) / 2)

    /// Whether the test that runs has one.
    @TaskLocal static var hasTurn = false

    struct Nested: Error, CustomStringConvertible {
        var description: String {
            "StoreHarness.run is inside another one. Both take a turn, so enough such tests would wait for each other."
        }
    }

    private struct State {
        var free: Int
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state: OSAllocatedUnfairLock<State>

    private init(count: Int) { state = OSAllocatedUnfairLock(initialState: State(free: count)) }

    /// Returns once there is one.
    func take() async {
        await withCheckedContinuation { turn in
            let isFree = state.withLock { state in
                guard state.free > 0 else {
                    state.waiting.append(turn)
                    return false
                }
                state.free -= 1
                return true
            }
            if isFree { turn.resume() }
        }
    }

    func giveBack() {
        let next = state.withLock { state in
            guard state.waiting.isEmpty else { return state.waiting.removeFirst() as CheckedContinuation<Void, Never>? }
            state.free += 1
            return nil
        }
        next?.resume()
    }
}
