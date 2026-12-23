import GaugeCore
import GaugeUI
import SwiftUI

/// When a menu bar item turns red, shared by all its instances: a switch with a threshold
/// slider, or just a switch for a rule without a threshold. Below it, "Notify Me" for the
/// same limit, which works with the red warning off too.
struct ItemWarningRow: View {
    /// Space between the warning switch, its label, the slider and the value.
    private static let warningSpacing: CGFloat = 10
    /// Width reserved for the threshold value, so the slider doesn't move as it changes.
    private static let thresholdValueWidth: CGFloat = 44

    let model: SettingsModel
    let item: MenuBarItem
    let rule: WarningRule

    /// Whether the threshold slider is being dragged; the menu bar updates when it ends.
    @State private var isEditingThreshold = false

    private var options: MenuBarOptions { model.options(item) }

    var body: some View {
        if rule.hasAdjustableThreshold {
            thresholdRow
        } else {
            Toggle(isOn: warningEnabledBinding) {
                Text(item.warningSwitchTitle ?? "Highlight in red")
            }
        }
        NotifyMeRow(isOn: alertBinding, hasLimit: rule.hasAdjustableThreshold)
    }

    /// "Highlight in red above" with its switch first, then the threshold slider and value.
    private var thresholdRow: some View {
        let title = warningTitle
        let value = item.formatThreshold(options.warningThreshold)
        return LabeledContent {
            HStack(spacing: Self.warningSpacing) {
                Slider(
                    value: thresholdBinding, in: rule.range, step: rule.step,
                    label: { title },
                    onEditingChanged: thresholdEditingChanged
                )
                .labelsHidden()
                .accessibilityValue(Text(verbatim: value))
                Text(verbatim: value)
                    .monospacedDigit()
                    .frame(minWidth: Self.thresholdValueWidth, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .disabled(!options.warningEnabled && !model.isAlertOn(item))
        } label: {
            HStack(spacing: Self.warningSpacing) {
                // The same small switch the form gives its own toggle rows.
                Toggle(isOn: warningEnabledBinding) { title }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    .fixedSize()
                title
                    .accessibilityHidden(true)
            }
        }
    }

    private var warningTitle: Text {
        switch rule.comparison {
        case .above: Text("Highlight in red above")
        case .below: Text("Highlight in red below")
        }
    }

    private func thresholdEditingChanged(_ isEditing: Bool) {
        isEditingThreshold = isEditing
        if !isEditing {
            model.updateMenuBar()
        }
    }

    private var warningEnabledBinding: Binding<Bool> {
        Binding(get: { options.warningEnabled }, set: { model.setWarningEnabled($0, item) })
    }

    private var alertBinding: Binding<Bool> {
        Binding(get: { model.isAlertOn(item) }, set: { model.setAlertEnabled($0, item) })
    }

    /// Saved on every step; the menu bar follows when the drag ends, or at once for
    /// changes made without dragging (keyboard, VoiceOver).
    private var thresholdBinding: Binding<Double> {
        Binding(
            get: { options.warningThreshold },
            set: { model.setWarningThreshold($0, item, updatesMenuBar: !isEditingThreshold) })
    }
}
