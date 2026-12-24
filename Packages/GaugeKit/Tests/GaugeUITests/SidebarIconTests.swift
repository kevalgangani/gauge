import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct SidebarIconTests {
    private func tile(_ symbolName: String) throws -> [NSColor?] {
        let icon = SidebarIcon(symbolName: symbolName, tint: .orange)
        return try #require(ViewRenderer.image(of: icon, width: 21, height: 21, isDark: false)).colors(columns: 0..<21)
    }

    /// A tile draws the filled symbol, whichever of the two it is given, as solid as Gauge's own.
    @Test(arguments: ["mic", "speaker.wave.2", "cup.and.saucer"])
    func anOutlineIsDrawnFilled(symbolName: String) throws {
        #expect(try tile(symbolName + ".fill") == tile(symbolName))
        #expect(try tile(symbolName) != tile("wifi"))
    }
}
