import Foundation
import GPUFeature
import SystemKit
import os

/// A GPU reader that returns whatever `statistics` currently holds; `nil` means no GPU.
final class FakeGPUReader: GPUReading {
    private let current: OSAllocatedUnfairLock<GPUStatistics?>

    private let reads = OSAllocatedUnfairLock(initialState: 0)

    /// How many reads have been made.
    var readCount: Int { reads.withLock { $0 } }

    /// Set, a read waits for it, so a test can act while one is running.
    let hold: DispatchSemaphore?

    init(_ statistics: GPUStatistics?, hold: DispatchSemaphore? = nil) {
        self.hold = hold
        current = OSAllocatedUnfairLock(initialState: statistics)
    }

    /// What the next read returns.
    var statistics: GPUStatistics? {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }

    func read() -> GPUStatistics? {
        reads.withLock { $0 += 1 }
        hold?.wait()
        return statistics
    }
}

/// GPU statistics with `utilization` of the device busy, on a 32-core "Apple M4 Max".
func gpu(_ utilization: Double, model: String? = "Apple M4 Max", cores: Int? = 32) -> GPUStatistics {
    GPUStatistics(
        deviceUtilization: utilization, rendererUtilization: nil, tilerUtilization: nil, model: model,
        coreCount: cores)
}
