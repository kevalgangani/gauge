import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins where a solid icon stands in the menu bar, on the pixels of a display that isn't
/// Retina, where half a point is seen at once.
@Suite @MainActor struct MenuBarIconLayoutTests {
    private func reading(
        _ symbol: String, _ value: String = "80%", _ level: Double? = 1, layout: MenuBarValueLayout = .symbolAndText
    ) -> MenuBarReading {
        MenuBarReading(
            valueText: value, fraction: level, history: [0.2, 0.8], warningValue: nil, symbolName: symbol,
            valueLayout: layout)
    }

    /// The label in full black: macOS's own label colour lets a little of the menu bar through.
    private func label(
        _ reading: MenuBarReading, style: MenuBarStyle = .value, size: MenuBarTextSize = .regular,
        color: RGBAColor? = RGBAColor(red: 0, green: 0, blue: 0)
    ) -> some View {
        MenuBarLabel(
            item: .fixture(), reading: reading,
            options: MenuBarOptions(
                style: style, showValue: true, warningEnabled: false, warningThreshold: 1,
                appearance: MenuBarAppearance(color: color, textSize: size))
        )
        .fixedSize()
    }

    /// The label's ink as rows of opacities, one for each point.
    private func ink(_ view: some View, scale: CGFloat = 1) throws -> [[CGFloat]] {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        return (0..<bitmap.pixelsHigh).map { row in
            (0..<bitmap.pixelsWide).map { bitmap.colorAt(x: $0, y: row)?.alphaComponent ?? 0 }
        }
    }

    private func rows(of ink: [[CGFloat]], columns: Range<Int>) -> ClosedRange<Int>? {
        let drawn = ink.indices.filter { row in columns.contains { ink[row][$0] > 0.5 } }
        guard let first = drawn.first, let last = drawn.last else { return nil }
        return first...last
    }

    private func firstInk(_ ink: [[CGFloat]], from column: Int) -> Int? {
        (column..<(ink.first?.count ?? 0)).first { across in ink.contains { $0[across] > 0.3 } }
    }

    /// The body's edges fall between two pixels, never through one.
    @Test func theBatteryIsSharpWithoutRetina() throws {
        let ink = try ink(label(reading("gauge.battery.full")))
        let body = try #require(rows(of: ink, columns: 8..<16))
        #expect(body.count == 11)
        for across in 8..<16 {
            #expect(ink[body.lowerBound][across] > 0.98 && ink[body.upperBound][across] > 0.98)
            if body.lowerBound > 0 { #expect(ink[body.lowerBound - 1][across] < 0.02) }
            if body.upperBound + 1 < ink.count { #expect(ink[body.upperBound + 1][across] < 0.02) }
        }
    }

    /// The digits fill 9 rows of pixels, and the icon one more above and one more below.
    @Test(arguments: ["gauge.battery.full", "gauge.disk", "gauge.memory", "gauge.gpu"])
    func theIconIsOnePointHigherThanTheDigitsOnBothSides(name: String) throws {
        let ink = try ink(label(reading(name)))
        let (icon, digits) = try rowsOfIconAndDigits(ink, name)
        #expect(digits.count == 9, "\(digits)")
        #expect(icon.lowerBound == digits.lowerBound - 1, "\(icon) \(digits)")
        #expect(icon.upperBound == digits.upperBound + 1, "\(icon) \(digits)")
    }

    /// Pins, a bulb or a round face take one more point, again on both sides.
    @Test(arguments: ["gauge.cpu", "gauge.temperature", "gauge.fans", "gauge.clock", "gauge.battery.plugged"])
    func noIconIsMuchHigherThanTheDigits(name: String) throws {
        let ink = try ink(label(reading(name)))
        let (icon, digits) = try rowsOfIconAndDigits(ink, name)
        let above = digits.lowerBound - icon.lowerBound
        let below = icon.upperBound - digits.upperBound
        #expect((1...2).contains(above) && (1...2).contains(below), "\(above) above, \(below) below")
    }

    private func rowsOfIconAndDigits(
        _ ink: [[CGFloat]], _ name: String
    ) throws -> (icon: ClosedRange<Int>, digits: ClosedRange<Int>) {
        let width = Int(try #require(GaugeIcon.named(name, level: 1)).size.width)
        return (
            try #require(rows(of: ink, columns: 0..<width)),
            try #require(rows(of: ink, columns: (width + 4)..<(width + 18)))
        )
    }

    /// The same space for every icon, however wide it is.
    @Test(arguments: [
        "gauge.cpu", "gauge.memory", "gauge.temperature", "gauge.battery.full", "gauge.disk", "gauge.gpu",
    ])
    func theValueStartsFivePointsAfterTheIcon(name: String) throws {
        let ink = try ink(label(reading(name)))
        let width = Int(try #require(GaugeIcon.named(name, level: 1)).size.width)
        let gap = try #require(firstInk(ink, from: width)) - width
        #expect((4...5).contains(gap), "\(gap)")
    }

    /// An item keeps room for its longest value. The room is behind a shorter one, never between it and the
    /// icon or the meter, or under one end of its caption.
    @Test(arguments: [MenuBarStyle.value, .labelValue, .ring, .bar, .graph, .histogram], ["5%", "62%"])
    func theRoomForALongerValueIsBehindTheText(style: MenuBarStyle, value: String) throws {
        let plain = reading("gauge.battery.full", value)
        var roomy = plain
        roomy.reservedValueTexts = ["100%"]
        let short = try ink(label(plain, style: style))
        let withRoom = try ink(label(roomy, style: style))
        let shortWidth = try #require(short.first).count
        let width = try #require(withRoom.first).count
        #expect(width > shortWidth)
        let start = { (ink: [[CGFloat]]) in ink.map { row in row.prefix(shortWidth - 1).map { $0 > 0.5 } } }
        #expect(start(withRoom) == start(short))
        #expect(withRoom.allSatisfy { $0.suffix(width - shortWidth - 1).allSatisfy { $0 < 0.02 } })
    }

    @Test func theHistogramKeepsTheSameSpace() throws {
        let ink = try ink(label(reading("gauge.battery.full"), style: .histogram))
        let gap = try #require(firstInk(ink, from: 25)) - 25
        #expect((4...5).contains(gap), "\(gap)")
    }

    /// Alone, the icon is as wide as its drawing, so the item's highlight is even on both sides.
    @Test func anIconAloneHasNoSpaceAfterIt() throws {
        let view = label(reading("gauge.vpn", layout: .symbolOnly))
        let width = try #require(GaugeIcon.named("gauge.vpn", level: nil)).size.width
        #expect(NSHostingView(rootView: view).fittingSize.width == width)
    }

    @Test func besideSmallTextTheIconIsSmaller() throws {
        let small = try ink(label(reading("gauge.battery.full"), size: .small), scale: 2)
        let body = try #require(rows(of: small, columns: 16..<28))
        #expect((17...19).contains(body.count), "\(body.count) half points")
    }

    @Test func theBodyIsAWholeNumberOfPointsHigh() {
        #expect(MenuBarLabel.iconScale(fontSize: 13) == 1)
        #expect(MenuBarLabel.iconScale(fontSize: 11) * 11 == 9)
    }

    /// The part beyond the value is there, but clearly weaker.
    @Test func theRestOfTheIconIsFaded() throws {
        let ink = try ink(label(reading("gauge.battery.full", "50%", 0.5)))
        let middle = ink.count / 2
        #expect(ink[middle][4] > 0.98)
        #expect((0.3...0.5).contains(ink[middle][18]), "\(ink[middle][18])")
    }

    /// The network icon takes its two arrows from the reading's two rates.
    @Test func theArrowsFollowTheTwoRates() throws {
        func network(down: Double, up: Double) -> MenuBarReading {
            MenuBarReading(
                valueText: "1 MB/s", fraction: max(down, up), history: [0.2], warningValue: nil,
                pair: MenuBarPair(
                    top: .init(symbol: "arrow.down", label: "Download", valueText: "1 MB/s", fraction: down),
                    bottom: .init(symbol: "arrow.up", label: "Upload", valueText: "0 kB/s", fraction: up)),
                symbolName: "gauge.network")
        }
        let downloading = try ink(label(network(down: 1, up: 0), style: .histogram))
        let uploading = try ink(label(network(down: 0, up: 1), style: .histogram))
        let strongest = { (ink: [[CGFloat]], columns: Range<Int>) in ink.flatMap { $0[columns] }.max() ?? 0 }
        #expect(strongest(downloading, 0..<7) > 0.9 && strongest(downloading, 9..<14) < 0.5)
        #expect(strongest(uploading, 0..<7) < 0.5 && strongest(uploading, 9..<14) > 0.9)
    }

    /// Set GAUGE_RENDER_DIR to write menu-bar-icons-{light,dark}.png, each icon on a tile, in a row and at six levels.
    @Test func rendersEveryIcon() throws {
        let levels = [0, 0.05, 0.25, 0.5, 0.8, 1]
        let sheet = Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            ForEach(GaugeIcon.drawings.keys.sorted(), id: \.self) { name in
                GridRow {
                    SidebarIcon(symbolName: name, tint: .blue)
                    DropdownSymbol(name: name).foregroundStyle(.secondary)
                    ForEach(levels, id: \.self) { level in
                        label(reading(name, level.formatted(.percent), level), color: nil)
                    }
                }
            }
        }
        .padding(10)
        .background(Color(nsColor: .windowBackgroundColor))
        let image = try #require(ViewRenderer.image(of: sheet.fixedSize(), width: 500, isDark: false))
        #expect(image.size.height > 300)
        try ViewRenderer.write(sheet, named: "menu-bar-icons", width: 500)
    }
}
