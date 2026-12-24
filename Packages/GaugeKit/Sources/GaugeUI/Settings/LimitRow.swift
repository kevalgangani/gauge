import GaugeCore
import SwiftUI

/// The rows of one warning in Settings: a switch that turns the reading red, its limit, and
/// "Notify Me" for the same limit. A rule without a limit has only the two switches.
///
/// Notify Me works with the red warning off too, so the limit can be set while either is on.
public struct LimitRow: View {
    private let rule: WarningRule
    private let title: Text?
    private let isOn: Binding<Bool>
    private let threshold: Binding<Double>
    private let notifies: Binding<Bool>
    private let format: (Double) -> String
    private let onThresholdEnd: () -> Void

    /// Creates the rows.
    ///
    /// - Parameters:
    ///   - rule: When the warning turns on, and which limits can be set.
    ///   - title: What the first switch does for a rule without a limit, for example "Highlight in red
    ///     when pressure is critical"; `nil` for "Turn red". With a limit the switch says on which side
    ///     of it the reading turns red.
    ///   - isOn: Whether the reading turns red.
    ///   - threshold: The limit, written at every step of a drag.
    ///   - notifies: Whether Gauge sends a notification.
    ///   - format: Writes a limit as text, for example "90%".
    ///   - onThresholdEnd: Called once the user has chosen a limit (see ``SliderRow``).
    public init(
        rule: WarningRule, title: Text? = nil, isOn: Binding<Bool>, threshold: Binding<Double>, notifies: Binding<Bool>,
        format: @escaping (Double) -> String, onThresholdEnd: @escaping () -> Void
    ) {
        // not a text: for who builds the app.
        assert(title == nil || !rule.hasAdjustableThreshold, "With a limit the switch names itself")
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
        Toggle(isOn: isOn) { switchTitle }
        if rule.hasAdjustableThreshold {
            SliderRow(
                title: Text("Limit", bundle: .module), value: threshold, in: rule.range, step: rule.step,
                text: format(threshold.wrappedValue), onEnd: onThresholdEnd
            )
            .disabled(!isOn.wrappedValue && !notifies.wrappedValue)
        }
        NotifyMeRow(isOn: notifies, limit: rule.hasAdjustableThreshold ? rule.comparison : nil)
    }

    private var switchTitle: Text {
        guard rule.hasAdjustableThreshold else { return title ?? Text("Turn red", bundle: .module) }
        return switch rule.comparison {
        case .above: Text("Turn red above a limit", bundle: .module)
        case .below: Text("Turn red below a limit", bundle: .module)
        }
    }
}
