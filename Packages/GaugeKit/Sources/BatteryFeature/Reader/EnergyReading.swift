import SystemKit

/// Every process's energy counter at one instant. On its own it says nothing about power;
/// ``processPower(from:to:elapsed:)`` compares two.
struct EnergySnapshot: Sendable, Equatable {
    /// The energy each of the user's processes has used since it started.
    let processes: [ProcessEnergy]
    /// Which app each process belongs to.
    var owners: ProcessOwners = .none
    /// When the counters were read.
    let timestamp: ContinuousClock.Instant
}

/// A source of energy snapshots; tests substitute a scripted one. It blocks, so callers run
/// it off the main actor.
protocol EnergyReading: Sendable {
    /// Reads every process's energy counter and owner.
    func read() throws -> EnergySnapshot
}

/// Reads the counters from the kernel through `SystemKit`.
struct SystemEnergyReader: EnergyReading {
    private let directory = ProcessDirectory()

    /// - Throws: `SystemKitError.valueMissing("ri_energy_nj")` when no process has used any
    ///   energy, not even Gauge: this Mac, or the virtual machine Gauge runs in, doesn't count it.
    func read() throws -> EnergySnapshot {
        let processes = Processes.energy()
        // Before looking up the owners, which takes a moment and isn't part of the interval.
        let timestamp = ContinuousClock.now
        guard processes.contains(where: { $0.nanojoules > 0 }) else {
            throw SystemKitError.valueMissing("ri_energy_nj")
        }
        return EnergySnapshot(processes: processes, owners: directory.owners(), timestamp: timestamp)
    }
}
