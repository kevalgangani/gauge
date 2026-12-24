import GaugeCore
import SwiftUI

/// Every style in the normal, warning and unavailable states, on a menu-bar-like strip.
private struct MenuBarLabelGallery: View {
    let showValue: Bool

    private let item = MenuBarItem(
        id: "preview", title: .verbatim("CPU"), caption: .verbatim("CPU"), symbolName: "cpu", tint: .blue,
        defaultEnabled: true, supportedStyles: MenuBarStyle.allCases,
        warningRule: WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true),
        reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })

    private let history = [0.2, 0.35, 0.3, 0.6, 0.45, 0.5, 0.7, 0.4, 0.38]
    private var states: [(String, MenuBarReading)] {
        [
            ("Normal", MenuBarReading(valueText: "38%", fraction: 0.38, history: history, warningValue: 0.38)),
            (
                "Warning",
                MenuBarReading(valueText: "96%", fraction: 0.96, history: history + [0.96], warningValue: 0.96)
            ),
            ("Unavailable", MenuBarReading(valueText: nil, fraction: nil, history: history, warningValue: nil)),
        ]
    }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            ForEach(states, id: \.0) { name, reading in
                GridRow {
                    Text(verbatim: name).foregroundStyle(.secondary)
                    ForEach(MenuBarStyle.allCases) { style in
                        MenuBarLabel(
                            item: item, reading: reading,
                            options: MenuBarOptions(
                                style: style, showValue: showValue, warningEnabled: true, warningThreshold: 0.9))
                    }
                }
            }
        }
        .padding()
    }
}

#Preview("Menu bar styles") { MenuBarLabelGallery(showValue: false) }

#Preview("Menu bar styles with value") { MenuBarLabelGallery(showValue: true) }
