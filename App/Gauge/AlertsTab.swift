import GaugeCore
import GaugeUI
import SwiftUI

/// The Alerts tab of a module's page: when each of its items turns red and sends a notification.
struct AlertsTab: View {
    let model: SettingsModel
    let module: SettingsModel.Module

    var body: some View {
        let limits = model.limits(of: module)
        Form {
            if let first = limits.first(where: \.rule.hasAdjustableThreshold) {
                Section {
                    AlertPreview(alert: sample(of: first.item, rule: first.rule))
                }
            }
            ForEach(limits, id: \.item.id) { item, rule in
                Section {
                    ItemLimitRows(model: model, item: item, rule: rule)
                } header: {
                    Text(item.title)
                }
            }
            module.feature.settingsSections(in: .alerts)
        }
        .formStyle(.grouped)
    }

    /// The alert of `item` a step past its limit, in the words of a real one.
    private func sample(of item: MenuBarItem, rule: WarningRule) -> AlertNotification {
        let limit = model.options(item).warningThreshold
        let past = rule.comparison == .above ? limit + rule.step : limit - rule.step
        let value = min(max(past, rule.range.lowerBound), rule.range.upperBound)
        return AlertNotification(
            item: item, featureID: module.id,
            reading: MenuBarReading(valueText: nil, fraction: nil, warningValue: value), rule: rule, limit: limit)
    }
}

/// One item's limit, shared by everything that shows the item.
private struct ItemLimitRows: View {
    let model: SettingsModel
    let item: MenuBarItem
    let rule: WarningRule

    var body: some View {
        LimitRow(
            rule: rule, title: title,
            isOn: Binding(
                get: { model.options(item).warningEnabled }, set: { model.setWarningEnabled($0, item) }),
            // Saved at every step; the menu bar follows when the slider is let go.
            threshold: Binding(
                get: { model.options(item).warningThreshold },
                set: { model.setWarningThreshold($0, item, updatesMenuBar: false) }),
            notifies: Binding(get: { model.isAlertOn(item) }, set: { model.setAlertEnabled($0, item) }),
            format: item.formatThreshold, onThresholdEnd: model.updateMenuBar)
    }

    private var title: Text {
        guard rule.hasAdjustableThreshold else {
            return item.warningSwitchTitle.map { Text($0) } ?? Text("Turn red")
        }
        return switch rule.comparison {
        case .above: Text("Turn red past a limit")
        case .below: Text("Turn red below a limit")
        }
    }
}

/// A picture of the notification an alert sends, in a corner of the screen.
private struct AlertPreview: View {
    let alert: AlertNotification

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: alert.title).fontWeight(.semibold)
                    Spacer(minLength: 8)
                    Text("now").font(.caption).foregroundStyle(.secondary)
                }
                Text(verbatim: alert.body)
            }
            .lineLimit(1)
        }
        .padding(10)
        .frame(width: 330)
        .background(.regularMaterial, in: .rect(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.vertical, 6)
        .background { DesktopBackdrop() }
        // It repeats what the rows say.
        .accessibilityHidden(true)
    }
}
