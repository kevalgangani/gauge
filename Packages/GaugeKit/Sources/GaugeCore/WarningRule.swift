/// Describes when a menu bar item should switch to its warning appearance.
///
/// A warning turns on at the threshold and off only once the value is ``margin`` back inside
/// it, so a value that hovers around the threshold doesn't make it flicker. The rule itself
/// remembers nothing: pass what it said last as `wasTriggered`.
public struct WarningRule: Sendable, Equatable {
    /// Which side of the threshold triggers the warning.
    public enum Comparison: String, Sendable {
        /// Triggers when the value is at or above the threshold.
        case above
        /// Triggers when the value is at or below the threshold.
        case below
    }

    /// Which side of the threshold triggers the warning.
    public let comparison: Comparison
    /// The allowed range for the threshold.
    public let range: ClosedRange<Double>
    /// The increment used when adjusting the threshold.
    public let step: Double
    /// The threshold used until the user changes it.
    public let defaultThreshold: Double
    /// Whether the warning is on until the user changes it.
    public let defaultEnabled: Bool
    /// How far back inside the threshold the value must come before a warning that is on
    /// turns off, in the value's own unit. Zero, for an on/off rule, turns it off at once.
    public let margin: Double

    /// Creates a rule. Give every rule with an adjustable threshold a `margin` a little wider
    /// than its value's usual wobble from one reading to the next.
    public init(
        comparison: Comparison,
        range: ClosedRange<Double>,
        step: Double,
        defaultThreshold: Double,
        defaultEnabled: Bool,
        margin: Double = 0
    ) {
        self.comparison = comparison
        self.range = range
        self.step = step
        self.defaultThreshold = defaultThreshold
        self.defaultEnabled = defaultEnabled
        self.margin = margin
    }

    /// A rule for how full or busy something is, 0...1: a limit from 50% to 100% in steps of 5, at 90% and
    /// off until the user changes it. See ``margin``.
    public static func fullness(margin: Double) -> WarningRule {
        WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
            margin: margin)
    }

    /// A switch-only rule: the warning is on or off, with no threshold to adjust. It
    /// triggers when the reported warning value is 1 (for example, "pressure is critical").
    public static func onOff(defaultEnabled: Bool) -> WarningRule {
        WarningRule(comparison: .above, range: 1...1, step: 1, defaultThreshold: 1, defaultEnabled: defaultEnabled)
    }

    /// Whether the user can move the threshold, so Settings shows a slider; false for
    /// ``onOff(defaultEnabled:)`` rules, which show only a switch.
    public var hasAdjustableThreshold: Bool { range.lowerBound < range.upperBound }

    /// Whether `value` triggers the warning. Always false when `enabled` is
    /// false or `value` is missing. The threshold is clamped into `range`; a value on
    /// the threshold triggers the warning. With `wasTriggered`, the rule's answer for the
    /// previous value, a value less than ``margin`` back inside the threshold still does.
    public func isTriggered(
        value: Double?, threshold: Double, enabled: Bool, wasTriggered: Bool = false
    ) -> Bool {
        guard enabled, let value else { return false }
        let limit = min(max(threshold, range.lowerBound), range.upperBound)
        let past =
            switch comparison {
            case .above: value - limit
            case .below: limit - value
            }
        if past >= 0 { return true }
        return wasTriggered && past > Self.rounding - margin
    }

    /// Smaller than any difference between two readings that means something, so that a
    /// value shown as exactly `margin` back inside counts as inside although 0.9 - 0.05
    /// isn't exactly 0.85.
    private static let rounding = 1e-9
}
