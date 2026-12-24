/// A feature that answers Combined's summary with a sample at once: the summary shows what the sampler
/// reads, and none of what only an open dropdown needs.
///
/// Without it a module's summary opens its whole dropdown, the ``Feature`` default, and reads all of
/// that.
public protocol SamplingFeature: Feature {
    /// Takes a sample now instead of waiting up to one interval for the next tick.
    func sampleNow()
}

extension SamplingFeature {
    /// Samples at once, and reads nothing that only the dropdown shows.
    public func summaryDidOpen() { sampleNow() }

    /// Nothing went on for it.
    public func summaryDidClose() {}
}
