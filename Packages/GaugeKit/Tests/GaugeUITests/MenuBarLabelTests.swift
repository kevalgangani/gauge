import AppKit
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct MenuBarLabelTests {
    private let rule = WarningRule(
        comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true)

    private func reading(_ text: String?, _ fraction: Double?) -> MenuBarReading {
        MenuBarReading(
            valueText: text, fraction: fraction, history: [0.1, 0.5], historyRange: 0...1,
            warningValue: fraction)
    }

    private func options(_ style: MenuBarStyle, showValue: Bool = false, warning: Bool = true)
        -> MenuBarOptions
    {
        MenuBarOptions(style: style, showValue: showValue, warningEnabled: warning, warningThreshold: 0.9)
    }

    private func width(_ label: MenuBarLabel) -> CGFloat {
        NSHostingView(rootView: label.fixedSize()).fittingSize.width
    }

    @Test func valueTextVisibilityPerStyle() {
        #expect(MenuBarLabel.showsValueText(style: .value, showValue: false))
        #expect(MenuBarLabel.showsValueText(style: .labelValue, showValue: false))
        #expect(!MenuBarLabel.showsValueText(style: .ring, showValue: false))
        #expect(MenuBarLabel.showsValueText(style: .ring, showValue: true))
    }

    @Test(arguments: MenuBarStyle.allCases)
    func widthFollowsTheValue(style: MenuBarStyle) {
        let item = MenuBarItem.fixture()
        let opts = options(style, showValue: true)
        func labelWidth(_ text: String?) -> CGFloat {
            width(MenuBarLabel(item: item, reading: reading(text, 0.5), options: opts))
        }
        #expect(labelWidth("5%") < labelWidth("100%"), "\(style)")
        // Monospaced digits: the same number of digits is the same width.
        #expect(labelWidth("12%") == labelWidth("47%"), "\(style)")
    }

    @Test func hiddenValueNarrowsMeterStyles() {
        let item = MenuBarItem.fixture()
        let r = reading("5%", 0.05)
        let bare = width(MenuBarLabel(item: item, reading: r, options: options(.ring)))
        let withValue = width(MenuBarLabel(item: item, reading: r, options: options(.ring, showValue: true)))
        #expect(bare < withValue)
    }

    @Test func warnsOnlyWhenTheRuleTriggers() {
        let item = MenuBarItem.fixture(warningRule: rule)
        #expect(MenuBarLabel(item: item, reading: reading("95%", 0.95), options: options(.value)).isWarning)
        #expect(MenuBarLabel(item: item, reading: reading("90%", 0.9), options: options(.value)).isWarning)
        #expect(!MenuBarLabel(item: item, reading: reading("50%", 0.5), options: options(.value)).isWarning)
        #expect(
            !MenuBarLabel(item: item, reading: reading("95%", 0.95), options: options(.value, warning: false))
                .isWarning)
        #expect(!MenuBarLabel(item: item, reading: reading(nil, nil), options: options(.value)).isWarning)
        #expect(
            !MenuBarLabel(item: .fixture(), reading: reading("95%", 0.95), options: options(.value)).isWarning)
    }

    @Test func accessibilityValueSaysNoDataWhenUnavailable() {
        #expect(MenuBarLabel.accessibilityValueText(for: reading("38%", 0.38)) == "38%")
        #expect(MenuBarLabel.accessibilityValueText(for: reading(nil, nil)) == "No data")
    }

    @Test func liveLabelReportsEachReading() {
        var current = reading("5%", 0.05)
        var reported: [MenuBarReading] = []
        let item = MenuBarItem(
            id: "x", title: "X", caption: "X", symbolName: "cpu", tint: .blue, defaultEnabled: true,
            reading: { current })
        let view = NSHostingView(
            rootView: LiveMenuBarLabel(item: item, options: options(.value)) { reported.append($0) })
        view.layoutSubtreeIfNeeded()
        #expect(reported == [current])
        current = reading("7%", 0.07)
        view.rootView = LiveMenuBarLabel(item: item, options: options(.value)) { reported.append($0) }
        view.layoutSubtreeIfNeeded()
        #expect(reported.last == current)
    }

    @Test func styleNamesComeFromTheModuleCatalog() {
        #expect(
            MenuBarStyle.allCases.map { String(localized: $0.displayName) } == [
                "Symbol & Value", "Label & Value", "Graph", "Ring", "Bar", "Histogram", "Text", "Stack",
            ])
    }

    private func pairedReading(down: String?, up: String?) -> MenuBarReading {
        let pair = MenuBarPair(
            top: .init(symbol: "arrow.down", label: "Download", valueText: down, fraction: down == nil ? nil : 0.5),
            bottom: .init(symbol: "arrow.up", label: "Upload", valueText: up, fraction: up == nil ? nil : 0.1))
        return MenuBarReading(
            valueText: down, fraction: 0.5, history: [0.1, 0.5], historyRange: 0...1, warningValue: nil,
            pair: pair)
    }

    @Test func pairedAccessibilityValueReadsBothHalves() {
        #expect(
            MenuBarLabel.accessibilityValueText(for: pairedReading(down: "1.2 MB/s", up: "80 kB/s"))
                == "Download 1.2 MB/s, Upload 80 kB/s")
        #expect(
            MenuBarLabel.accessibilityValueText(for: pairedReading(down: "1.2 MB/s", up: nil))
                == "Download 1.2 MB/s, Upload No data")
    }

    @Test(arguments: MenuBarStyle.allCases)
    func pairDoesNotChangeSingleValueItems(style: MenuBarStyle) {
        let plain = reading("5%", 0.05)
        let explicit = MenuBarReading(
            valueText: "5%", fraction: 0.05, history: [0.1, 0.5], historyRange: 0...1, warningValue: 0.05,
            pair: nil)
        #expect(plain.pair == nil)
        #expect(explicit == plain)
        #expect(MenuBarLabel.accessibilityValueText(for: plain) == "5%")
        let item = MenuBarItem.fixture()
        let opts = options(style, showValue: true)
        #expect(
            width(MenuBarLabel(item: item, reading: plain, options: opts))
                == width(MenuBarLabel(item: item, reading: explicit, options: opts)))
    }

    @Test(arguments: MenuBarStyle.allCases)
    func pairedWidthFollowsTheValues(style: MenuBarStyle) {
        let item = MenuBarItem.fixture()
        let opts = options(style, showValue: true)
        func labelWidth(down: String?, up: String?) -> CGFloat {
            width(MenuBarLabel(item: item, reading: pairedReading(down: down, up: up), options: opts))
        }
        #expect(labelWidth(down: "1 kB/s", up: "0 kB/s") < labelWidth(down: "999 MB/s", up: "12 MB/s"), "\(style)")
        if style == .value || style == .labelValue {
            // Two stacked lines: the wider one sets the width, whichever it is.
            #expect(
                labelWidth(down: "999 MB/s", up: "1 kB/s") == labelWidth(down: "1 kB/s", up: "999 MB/s"),
                "\(style)")
        }
    }
}
