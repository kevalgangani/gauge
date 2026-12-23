import GaugeCore
import SwiftUI

/// The rows of one warning in Settings: a switch that turns the reading red, its limit, and
/// "Notify Me" for the same limit. A rule without a limit has only the two switches.
///
/// Notify Me works with the red warning off too, so the limit can be set while either is on.
public struct LimitRow: View {
    private let rule: WarningRule
    private let title: Text
    private let isOn: Binding<Bool>
    private let threshold: Binding<Double>
    private let notifies: Binding<Bool>
    private let format: (Double) -> String
    private let onThresholdEnd: () -> Void

    /// Creates the rows.
    ///
    /// - Parameters:
    ///   - rule: When the warning turns on, and which limits can be set.
    ///   - title: What the first switch does, for example "Turn red past a limit".
    ///   - isOn: Whether the reading turns red.
    ///   - threshold: The limit, written at every step of a drag.
    ///   - notifies: Whether Gauge sends a notification.
    ///   - format: Writes a limit as text, for example "90%".
    ///   - onThresholdEnd: Called once the user has chosen a limit (see ``SliderRow``).
    public init(
        rule: WarningRule, title: Text, isOn: Binding<Bool>, threshold: Binding<Double>, notifies: Binding<Bool>,
        format: @escaping (Double) -> String, onThresholdEnd: @escaping () -> Void
    ) {
        self.rule = rule
        self.title = title
        self.isOn = isOn
        self.threshold = threshold
        self.notifies = notifies
        self.format = format
        self.onThresholdEnd = onThresholdEnd
    }

    /// The rows.
    public var body: some View {
        Toggle(isOn: isOn) { title }
        if rule.hasAdjustableThreshold {
            SliderRow(
                title: Text("Limit", bundle: .module), value: threshold, in: rule.range, step: rule.step,
                text: format(threshold.wrappedValue), onEnd: onThresholdEnd
            )
            .disabled(!isOn.wrappedValue && !notifies.wrappedValue)
        }
        NotifyMeRow(isOn: notifies, hasLimit: rule.hasAdjustableThreshold)
    }
}
