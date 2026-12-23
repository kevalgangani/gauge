import GaugeUI
import SystemKit

@testable import BatteryFeature
@testable import CPUFeature
@testable import GPUFeature

// Readers that say as little as a module needs to have its items.

struct NoCPU: CPUReading {
    struct Failure: Error {}
    func read(includeProcesses: Bool) throws -> CPUSnapshot { throw Failure() }
}

struct SteadyGPU: GPUReading {
    func read() -> GPUStatistics? {
        GPUStatistics(
            deviceUtilization: 0, rendererUtilization: nil, tilerUtilization: nil, model: nil, coreCount: nil)
    }
}

struct SteadyBattery: BatteryReading {
    struct Failure: Error {}
    func hasBattery() -> Bool { true }
    func read() throws -> BatterySnapshot { throw Failure() }
}
