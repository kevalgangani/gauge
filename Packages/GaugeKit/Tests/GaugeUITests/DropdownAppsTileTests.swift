import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct DropdownAppsTileTests {
    /// The icon starts where the title above it does, and not where the clear margin does that every app
    /// icon has around it. Finder is on every Mac.
    @Test func theIconsStartUnderTheirTitle() throws {
        let tile = DropdownAppsTile(bundleIDs: ["com.apple.finder"])
            .padding(.leading, DropdownContainer<EmptyView, EmptyView>.inset)
        let image = try #require(ViewRenderer.image(of: tile, width: 306, isDark: false))
        // The title takes the upper 25 points. The icon's shadow is no part of its edge.
        let icon = try #require(image.drawnColumns(in: 0...60, rows: 30..<Int(image.size.height), above: 0.6))
        #expect((13...14).contains(icon.lowerBound), "\(icon)")
    }
}
