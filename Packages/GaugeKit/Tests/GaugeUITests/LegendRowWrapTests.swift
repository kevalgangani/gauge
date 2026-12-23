import AppKit
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct LegendRowWrapTests {
    private var legend: LegendRow {
        LegendRow(
            items: ["App", "Wired", "Compressed", "Free"].map {
                LegendItem(color: .blue, label: "\($0)", value: "25%")
            })
    }

    private func height(width: CGFloat) -> CGFloat {
        NSHostingView(rootView: legend.frame(width: width)).fittingSize.height
    }

    /// Entries that don't fit side by side stand on two lines rather than being cut short.
    @Test func entriesTooWideForOneLineTakeTwo() {
        let oneLine = height(width: 400)
        #expect(oneLine < 20)
        #expect(height(width: 180) > oneLine * 1.8)
    }
}
