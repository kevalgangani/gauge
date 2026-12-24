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

    /// A tile draws the filled symbol, whichever of the two it is given, as solid as Gauge's own.
    @Test(arguments: ["mic", "speaker.wave.2", "cup.and.saucer"])
    func anOutlineIsDrawnFilled(symbolName: String) throws {
        #expect(try tile(symbolName + ".fill") == tile(symbolName))
        #expect(try tile(symbolName) != tile("wifi"))
    }

    /// Wide or narrow, the icon stands in the middle of its tile and keeps clear of the edges.
    @Test(arguments: [
        "gauge.cpu", "gauge.memory", "gauge.temperature", "gauge.battery.full", "gauge.general", "gauge.combined",
        "gauge.bluetooth", "gauge.clock",
    ])
    func gaugesOwnIconsAreCentred(symbolName: String) throws {
        let icon = SidebarIcon(symbolName: symbolName, tint: .black)
        let image = try #require(ViewRenderer.image(of: icon, width: 20, height: 20, isDark: false))
        let white = { (color: NSColor?) in (color?.redComponent ?? 0) > 0.75 && (color?.alphaComponent ?? 0) > 0.9 }
        let columns = (0..<20).filter { image.colors(columns: $0..<($0 + 1)).contains(where: white) }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        #expect(first >= 2 && last <= 17, "\(first) to \(last)")
        #expect(abs(first - (19 - last)) <= 1, "\(first) to \(last)")
    }

    /// From top to bottom too, to half a point: 13 points can't be in the middle of 20 on whole ones. The
    /// picture has two pixels a point, so half a point more above and less below is two.
    @Test(arguments: ["gauge.battery.full", "gauge.memory", "gauge.cpu", "gauge.gpu"])
    func gaugesOwnIconsAreCentredFromTopToBottom(symbolName: String) throws {
        let icon = SidebarIcon(symbolName: symbolName, tint: .black)
        let image = try #require(ViewRenderer.image(of: icon, width: 20, height: 20, isDark: false))
        let rows = (0..<image.pixelsHigh).filter { row in
            (4..<(image.pixelsWide - 4)).contains { column in
                let color = image.colorAt(x: column, y: row)?.usingColorSpace(.sRGB)
                return (color?.redComponent ?? 0) > 0.6 && (color?.alphaComponent ?? 0) > 0.9
            }
        }
        let first = try #require(rows.first)
        let last = try #require(rows.last)
        #expect(abs(first - (image.pixelsHigh - 1 - last)) <= 2, "\(first) to \(last) of \(image.pixelsHigh)")
    }
}
