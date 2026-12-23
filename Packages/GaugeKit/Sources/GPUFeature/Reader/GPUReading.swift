import SystemKit

/// A source of GPU utilisation readings.
///
/// The model talks to this protocol rather than to `SystemKit` directly, so tests can
/// substitute a fake. Implementations may block briefly; the model calls them off the main actor.
public protocol GPUReading: Sendable {
    /// The GPU's current statistics, or `nil` if this Mac's GPU reports none.
    func read() -> GPUStatistics?
}

/// Reads GPU utilisation from the IOKit registry via `SystemKit`.
public struct SystemGPUReader: GPUReading {
    /// Creates a reader.
    public init() {}

    /// The busiest accelerator's statistics (`GPURegistry.read()`).
    public func read() -> GPUStatistics? { GPURegistry.read() }
}
