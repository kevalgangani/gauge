import GaugeCore
import SystemKit

/// A held request that keeps the Mac awake.
@MainActor
protocol SleepPrevention {
    /// Lets the Mac sleep again.
    func release()
}

/// Asks macOS to keep the Mac awake. Tests use a fake, so they never do.
@MainActor
protocol SleepPreventing {
    /// Keeps `kind` awake until the returned request is released.
    func prevent(_ kind: PowerAssertionKind) throws -> any SleepPrevention
}

/// ``SleepPreventing`` through ``SystemKit/PowerAssertion``.
struct SystemSleepPreventer: SleepPreventing {
    /// The assertion's name, as `pmset -g assertions` lists it.
    static let assertionName = "Gauge Keep Awake"  // not a text: only `pmset` shows it.

    private struct Held: SleepPrevention {
        let assertion: PowerAssertion

        func release() {
            do {
                try assertion.release()
            } catch {
                Log.logger(category: "keepAwake")
                    .error("Couldn't release the assertion: \(String(describing: error), privacy: .public)")
            }
        }
    }

    func prevent(_ kind: PowerAssertionKind) throws -> any SleepPrevention {
        Held(assertion: try PowerAssertion(kind, name: Self.assertionName))
    }
}
