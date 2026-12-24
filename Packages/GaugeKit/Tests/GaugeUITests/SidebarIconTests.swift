import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct SidebarIconTests {
    private func tile(_ symbolName: String) throws -> [NSColor?] {
        let icon = SidebarIcon(symbolName: symbolName, tint: .orange)
        return try #require(ViewRenderer.image(of: icon, width: 20, height: 20, isDark: false)).colors(columns: 0..<20)
    }

    /// A tile draws the outline, whichever of the two it is given.
    @Test(arguments: ["mic", "speaker.wave.2", "cup.and.saucer"])
    func aFilledSymbolIsDrawnAsItsOutline(symbolName: String) throws {
        #expect(try tile(symbolName + ".fill") == tile(symbolName))
        #expect(try tile(symbolName) != tile("wifi"))
    }
}
