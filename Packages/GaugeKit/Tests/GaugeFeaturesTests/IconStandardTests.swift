import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeFeatures
@testable import GaugeUI

/// The one standard for every icon in the app: on a tile it stands in the exact middle, to the pixel, on
/// displays with and without Retina.
@Suite @MainActor struct IconStandardTests {
    /// Every symbol a tile shows: the modules', their menu bar items' and those of Settings' own pages.
    private static var symbols: [String] {
        let features = FeatureRegistry.makeAll()
        let shown = features.flatMap { [type(of: $0).symbolName] + $0.menuBarItems.map(\.symbolName) }
        return Set(
            shown + GaugeIcon.drawings.keys + [
                "rectangle.on.rectangle", "text.viewfinder", "clipboard", "arrow.left.and.right",
            ]
        ).sorted()
    }

    /// The space around the icon on its tile, in pixels.
    private struct Margins {
        let left: Int
        let right: Int
        let top: Int
        let bottom: Int
    }

    private func margins(_ symbol: String, scale: CGFloat) throws -> Margins {
        let tile = SidebarIcon(symbolName: symbol, tint: .black).environment(\.displayScale, scale)
        let renderer = ImageRenderer(content: tile)
        renderer.scale = scale
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        func isIcon(_ column: Int, _ row: Int) -> Bool {
            let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB)
            return (color?.redComponent ?? 0) > 0.3 && (color?.alphaComponent ?? 0) > 0.9
        }
        let (wide, high) = (bitmap.pixelsWide, bitmap.pixelsHigh)
        let columns = (0..<wide).filter { column in (0..<high).contains { isIcon(column, $0) } }
        let rows = (0..<high).filter { row in (0..<wide).contains { isIcon($0, row) } }
        return Margins(
            left: try #require(columns.first), right: wide - 1 - (try #require(columns.last)),
            top: try #require(rows.first), bottom: high - 1 - (try #require(rows.last)))
    }

    @Test(arguments: [1, 2] as [CGFloat])
    func everyIconIsInTheExactMiddleOfItsTile(scale: CGFloat) throws {
        #expect(Self.symbols.count > 25)
        for symbol in Self.symbols {
            let space = try margins(symbol, scale: scale)
            #expect(space.left == space.right && space.top == space.bottom, "\(symbol) at \(scale)x: \(space)")
        }
    }

    /// Every icon has the same room around it: 4 points at least, a little less than a fifth of the tile. One
    /// that is wider looks squeezed in beside the others.
    @Test(arguments: [1, 2] as [CGFloat])
    func everyIconHasRoomOnItsTile(scale: CGFloat) throws {
        for symbol in Self.symbols {
            let space = try margins(symbol, scale: scale)
            let least = min(space.left, space.right, space.top, space.bottom)
            #expect(CGFloat(least) >= 4 * scale, "\(symbol) at \(scale)x: \(space)")
        }
    }

    /// In the menu bar every icon, macOS's too, has the digits' middle line and the same space to them.
    @Test func everyIconInTheMenuBarStandsOnTheLineOfTheDigits() throws {
        // The microphone stands there alone, without a text.
        let items = FeatureRegistry.makeAll().flatMap(\.menuBarItems).filter {
            $0.supportedStyles.contains(.value) && $0.reading().valueLayout != .symbolOnly
        }
        #expect(items.count > 10)
        for item in items {
            let reading = MenuBarReading(valueText: "80%", fraction: 1, warningValue: nil)
            let options = MenuBarOptions(
                style: .value, showValue: true, warningEnabled: false, warningThreshold: 1,
                appearance: MenuBarAppearance(color: RGBAColor(red: 0, green: 0, blue: 0)))
            let renderer = ImageRenderer(content: MenuBarLabel(item: item, reading: reading, options: options))
            renderer.scale = 2
            let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            func isInk(_ column: Int, _ row: Int) -> Bool {
                (bitmap.colorAt(x: column, y: row)?.alphaComponent ?? 0) > 0.3
            }
            func rows(_ columns: Range<Int>) throws -> ClosedRange<Int> {
                let drawn = (0..<bitmap.pixelsHigh).filter { row in columns.contains { isInk($0, row) } }
                return try #require(drawn.first)...(try #require(drawn.last))
            }
            let inked = (0..<bitmap.pixelsWide).filter { column in
                (0..<bitmap.pixelsHigh).contains { isInk(column, $0) }
            }
            // The digit 8 begins about 26 points before the end; the widest gap before it is the one looked for.
            let gaps = zip(inked, inked.dropFirst()).filter { $1 - $0 > 5 }
            let gap = try #require(gaps.last, "\(item.id)")
            let (icon, digits) = (try rows(0..<(gap.0 + 1)), try rows(gap.1..<(gap.1 + 14)))
            let above = digits.lowerBound - icon.lowerBound
            let below = icon.upperBound - digits.upperBound
            #expect((8...11).contains(gap.1 - gap.0 - 1), "\(item.id): \(gap)")
            #expect(abs(above - below) <= 1, "\(item.id): \(above) above, \(below) below")
        }
    }

    /// In a dropdown's rows the icons stand in the middle of their column, under each other.
    @Test(arguments: [1, 2] as [CGFloat])
    func everyIconIsInTheMiddleOfItsColumn(scale: CGFloat) throws {
        for symbol in Self.symbols {
            let row = DropdownSymbol(name: symbol).foregroundStyle(.black).environment(\.displayScale, scale)
            let renderer = ImageRenderer(content: row)
            renderer.scale = scale
            let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            #expect(CGFloat(bitmap.pixelsWide) == DropdownSymbol.column * scale, "\(symbol)")
            let columns = (0..<bitmap.pixelsWide).filter { column in
                (0..<bitmap.pixelsHigh).contains { (bitmap.colorAt(x: column, y: $0)?.alphaComponent ?? 0) > 0.3 }
            }
            let left = try #require(columns.first, "\(symbol)")
            let right = bitmap.pixelsWide - 1 - (try #require(columns.last))
            #expect(left == right, "\(symbol) at \(scale)x: \(left) and \(right)")
        }
    }

    /// Symbols of macOS, such as a device's, are placed by what one sees of them, to one pixel.
    @Test(arguments: [
        "airpods", "airpodspro", "keyboard", "magicmouse", "rectangle.and.hand.point.up.left", "wifi",
        "network", "cube", "square.grid.2x2", "server.rack", "arrow.up.circle", "arrow.left.arrow.right.circle",
        "laptopcomputer", "display", "hifispeaker.fill", "arrow.up", "arrow.down",
    ])
    func symbolsOfMacOSAreCentredToo(symbol: String) throws {
        let space = try margins(symbol, scale: 2)
        #expect(abs(space.left - space.right) <= 1 && abs(space.top - space.bottom) <= 1, "\(space)")
    }

    /// Set GAUGE_RENDER_DIR to write icon-tiles-{1x,2x}.png: every tile.
    @Test func rendersEveryTile() throws {
        for scale in [1, 2] as [CGFloat] {
            let sheet = Grid(horizontalSpacing: 11, verticalSpacing: 11) {
                ForEach(Array(stride(from: 0, to: Self.symbols.count, by: 10)), id: \.self) { start in
                    GridRow {
                        ForEach(Self.symbols[start..<min(start + 10, Self.symbols.count)], id: \.self) { symbol in
                            SidebarIcon(symbolName: symbol, tint: .blue)
                        }
                    }
                }
            }
            .padding(10)
            .background(Color(white: 0.13))
            .environment(\.displayScale, scale)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = scale
            let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            #expect(CGFloat(bitmap.pixelsWide) == 329 * scale)
            guard let folder = ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"] else { continue }
            let file = URL(filePath: folder).appending(path: "icon-tiles-\(Int(scale))x.png")
            try bitmap.representation(using: .png, properties: [:])?.write(to: file)
        }
    }
}
