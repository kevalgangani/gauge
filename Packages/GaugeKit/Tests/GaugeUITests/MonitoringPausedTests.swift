import AppKit
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

/// While monitoring is paused, menu bar labels keep their last value but draw dimmed, and
/// dropdown headers say so.
@Suite @MainActor struct MonitoringPausedTests {
    private let reading = MenuBarReading(valueText: "42%", fraction: 0.42, warningValue: 0.42)

    /// The highest alpha of any pixel the label draws.
    private func maxAlpha(paused: Bool) throws -> CGFloat {
        let label = MenuBarLabel(
            item: .fixture(reading: reading), reading: reading,
            options: MenuBarOptions(style: .value, showValue: true, warningEnabled: false, warningThreshold: 0)
        )
        .fixedSize()
        .environment(\.isMonitoringPaused, paused)
        let renderer = ImageRenderer(content: label)
        renderer.scale = 2
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        var highest: CGFloat = 0
        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh {
                highest = max(highest, bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0)
            }
        }
        return highest
    }

    @Test func monitoringIsNotPausedByDefault() {
        #expect(EnvironmentValues().isMonitoringPaused == false)
    }

    @Test func pausedLabelsAreDimmed() throws {
        // The label colour itself is slightly translucent, so compare the two.
        let live = try maxAlpha(paused: false)
        #expect(live > 0.5)
        #expect(try maxAlpha(paused: true) < live * 0.5)
    }

    @Test func pausedLabelsStillReadTheirValue() {
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "42%")
    }

    @Test func headerNamesThePause() {
        #expect(DropdownHeader.statusText(isPaused: true) == "Paused")
        #expect(DropdownHeader.statusText(isPaused: false) == nil)
    }
}
