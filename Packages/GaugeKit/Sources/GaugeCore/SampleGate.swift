/// Lets one sample of a model run at a time.
///
/// A sample asked for while another is still reading (the dropdown opening during a tick,
/// say) doesn't run alongside it, where it could finish out of order: it runs once, right
/// after the one in flight. Several asked for meanwhile run as one.
///
/// A model that forgets its readings when its module stops says so with ``drop()``: a sample still reading
/// then compares ``drops`` from before and after, and leaves out what came for the time before.
public struct SampleGate: Sendable {
    private var isBusy = false
    private var isAskedAgain = false
    /// How often the samples in flight were dropped.
    public private(set) var drops = 0

    /// Creates an open gate.
    public init() {}

    /// Whether a sample may start now. If not, one more runs when the current one ends.
    public mutating func enter() -> Bool {
        guard !isBusy else {
            isAskedAgain = true
            return false
        }
        isBusy = true
        return true
    }

    /// Has the sample in flight, if there is one, count for nothing.
    public mutating func drop() { drops += 1 }

    /// Ends a sample. True when another was asked for meanwhile: the gate stays closed and
    /// the caller samples again.
    public mutating func leave() -> Bool {
        guard isAskedAgain else {
            isBusy = false
            return false
        }
        isAskedAgain = false
        return true
    }
}
