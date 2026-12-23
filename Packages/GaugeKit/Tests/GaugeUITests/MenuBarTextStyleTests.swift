import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins the Text style (the value alone) and the Stack style (a pair's two texts, one over the
/// other, without arrows).
@Suite @MainActor struct MenuBarTextStyleTests {
    private func reading(_ text: String?, pair: MenuBarPair? = nil) -> MenuBarReading {
        MenuBarReading(valueText: text, fraction: nil, warningValue: nil, pair: pair)
    }

    private func pair(_ top: String?, _ bottom: String?, symbol: String = "arrow.down") -> MenuBarPair {
        MenuBarPair(
            top: .init(symbol: symbol, label: "City", valueText: top, fraction: nil),
            bottom: .init(symbol: symbol, label: "Time", valueText: bottom, fraction: nil))
    }

    private func label(
        _ reading: MenuBarReading, _ style: MenuBarStyle, _ appearance: MenuBarAppearance = .standard
    ) -> MenuBarLabel {
        MenuBarLabel(
            item: .fixture(supportedStyles: MenuBarStyle.allCases), reading: reading,
            options: MenuBarOptions(
                style: style, showValue: false, warningEnabled: false, warningThreshold: 1, appearance: appearance))
    }

    private func size(_ view: some View) -> CGSize {
        NSHostingView(rootView: view.fixedSize()).fittingSize
    }

    private func small(_ text: String) -> some View {
        Text(verbatim: text).font(MenuBarLabel.pairFont)
    }

    @Test func textDrawsTheValueAlone() {
        let value = Text(verbatim: "9:41").font(MenuBarLabel.valueFont)
        #expect(size(label(reading("9:41"), .text)).width == size(value).width)
        #expect(size(label(reading("9:41"), .text)).width < size(label(reading("9:41"), .value)).width)
        // With a pair too: Text is one line whatever else the reading has.
        #expect(size(label(reading("9:41", pair: pair("Tokyo", "2:41")), .text)).width == size(value).width)
    }

    @Test func textKeepsRoomForItsWidestValue() {
        var steady = reading("5%")
        steady.reservedValueTexts = ["100%"]
        #expect(size(label(steady, .text)).width == size(label(reading("100%"), .text)).width)
    }

    @Test func stackDrawsTheTwoTextsWithoutArrows() {
        let stack = size(label(reading("9:41", pair: pair("Cupertino", "9:41")), .stack))
        #expect(stack.width == size(small("Cupertino")).width)
        #expect(stack.height == 2 * size(small("9:41")).height)
        #expect(stack.width < size(label(reading("9:41", pair: pair("Cupertino", "9:41")), .value)).width)
    }

    @Test func stackKeepsRoomForItsWidestTexts() {
        var steady = pair("1 GB", "2 GB")
        steady.reservedValueTexts = ["99.99 GB"]
        #expect(size(label(reading(nil, pair: steady), .stack)).width == size(small("99.99 GB")).width)
    }

    @Test func stackWithoutAPairDrawsTheValueAlone() {
        #expect(size(label(reading("9:41"), .stack)) == size(label(reading("9:41"), .text)))
    }

    @Test(arguments: [MenuBarStyle.text, .stack])
    func smallTextIsNarrower(style: MenuBarStyle) {
        let reading = reading("Wed 9:41", pair: pair("Cupertino", "9:41"))
        var appearance = MenuBarAppearance.standard
        appearance.textSize = .small
        #expect(size(label(reading, style, appearance)).width < size(label(reading, style)).width)
    }

    /// A clock offers Stack beside Symbol & Value: its pair has no symbols, so only Stack draws it.
    @Test func aPairWithoutSymbolsIsDrawnByStackAlone() {
        let clock = reading("9:41", pair: pair("Cupertino", "9:41", symbol: ""))
        #expect(size(label(clock, .value)) == size(label(reading("9:41"), .value)))
        #expect(size(label(clock, .labelValue)) == size(label(reading("9:41"), .labelValue)))
        #expect(size(label(clock, .stack)).width == size(small("Cupertino")).width)
    }

    @Test func writesAPicture() throws {
        let readings = [
            reading("9:41 AM", pair: pair("Cupertino", "9:41 AM", symbol: "")),
            reading("1.2 MB/s", pair: pair("1.2 MB/s", "80 kB/s")), reading(nil, pair: pair(nil, nil, symbol: "")),
        ]
        let gallery = VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(readings.enumerated()), id: \.offset) { _, reading in
                HStack(spacing: 20) {
                    ForEach([MenuBarStyle.text, .stack, .value]) { style in label(reading, style) }
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor))
        try ViewRenderer.write(gallery, named: "menu-bar-text-stack", width: 320)
    }
}
