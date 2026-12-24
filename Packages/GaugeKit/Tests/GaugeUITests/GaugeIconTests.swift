import SwiftUI
import Testing

@testable import GaugeUI

/// Pins Gauge's own icons: how big they are, that their bodies stand on one line, and that they
/// fill up with the value beside them.
struct GaugeIconTests {
    private static let names = [
        "gauge.cpu", "gauge.gpu", "gauge.load", "gauge.memory", "gauge.temperature", "gauge.network", "gauge.disk",
        "gauge.disk.volume", "gauge.battery.full", "gauge.battery.charging", "gauge.battery.plugged",
    ]
    /// The icons with one look for every value.
    private static let unchanging = [
        "gauge.fans", "gauge.vpn", "gauge.vpn.off", "gauge.clock", "gauge.memory.pages", "gauge.disk.activity",
        "gauge.country", "gauge.bluetooth", "gauge.combined", "gauge.general", "gauge.about",
    ]
    private static let all = names + unchanging
    private static let levels: [Double?] = [nil, 0, 0.02, 0.37, 0.5, 0.98, 1]
    /// Where a body begins and ends, from top to bottom: 11 points, one more than the digits
    /// have above and below.
    private static let body: ClosedRange<CGFloat> = 1...12

    private func icon(_ name: String, _ level: Double? = nil, _ second: Double? = nil) throws -> GaugeIcon {
        try #require(GaugeIcon.named(name, level: level, secondLevel: second))
    }

    /// Points a quarter of a point apart over the whole icon.
    private func points(of icon: GaugeIcon) -> [CGPoint] {
        stride(from: 0.125, to: icon.size.width, by: 0.25).flatMap { across in
            stride(from: 0.125, to: icon.size.height, by: 0.25).map { CGPoint(x: across, y: $0) }
        }
    }

    /// How much of the icon is drawn at full strength, 0 to 1.
    private func solidShare(_ icon: GaugeIcon) -> Double {
        let solid = points(of: icon).filter { icon.solid.contains($0) }.count
        let faded = points(of: icon).filter { icon.faded.contains($0) }.count
        return Double(solid) / Double(max(solid + faded, 1))
    }

    @Test(arguments: all)
    func theIconFillsItsWidthAndStaysInItsHeight(name: String) throws {
        for level in Self.levels {
            let icon = try icon(name, level, level)
            let drawn = icon.solid.boundingRect.union(icon.faded.boundingRect)
            #expect(abs(drawn.minX) < 0.35, "\(level ?? -1): \(drawn)")
            #expect(abs(drawn.maxX - icon.size.width) < 0.35, "\(level ?? -1): \(drawn)")
            #expect(drawn.minY > -0.01 && drawn.maxY < icon.size.height + 0.01, "\(level ?? -1): \(drawn)")
            #expect(icon.size.height == 13 && icon.size.width == icon.size.width.rounded())
        }
    }

    /// Every icon has the digits' middle, and none is much higher or lower than another.
    @Test(arguments: all)
    func theIconIsCentredOnTheDigits(name: String) throws {
        let icon = try icon(name, 0.5, 0.5)
        let drawn = icon.solid.boundingRect.union(icon.faded.boundingRect)
        #expect(abs(drawn.midY - 6.5) < 0.26, "\(drawn)")
        #expect(drawn.height > 10.9 && drawn.height < 13.01, "\(drawn)")
    }

    /// What is wider than high is exactly as high as the others of its kind.
    @Test(arguments: [
        "gauge.battery.full", "gauge.memory", "gauge.gpu", "gauge.disk", "gauge.disk.volume", "gauge.load",
        "gauge.network",
    ])
    func aWideIconIsElevenPointsHigh(name: String) throws {
        let icon = try icon(name, 0.5, 0.5)
        let drawn = icon.solid.boundingRect.union(icon.faded.boundingRect)
        #expect(abs(drawn.minY - Self.body.lowerBound) < 0.06, "\(drawn)")
        #expect(abs(drawn.maxY - Self.body.upperBound) < 0.06, "\(drawn)")
    }

    /// The two are drawn over each other, so a point in both would look darker than either.
    @Test(arguments: all)
    func nothingIsBothSolidAndFaded(name: String) throws {
        for level in Self.levels {
            let icon = try icon(name, level, level)
            #expect(points(of: icon).allSatisfy { !(icon.solid.contains($0) && icon.faded.contains($0)) })
        }
    }

    @Test func otherSymbolsHaveNoSolidIcon() {
        #expect(GaugeIcon.named("cpu", level: 1) == nil)
        #expect(GaugeIcon.named("gauge.nothing", level: 1) == nil)
        #expect(GaugeIcon.isGaugeIcon("gauge.cpu") && !GaugeIcon.isGaugeIcon("cpu"))
    }

    // MARK: - Levels

    /// A body of 22 by 11 points and a tip: macOS's own has 23 by 12, beside no digits.
    @Test func theBatteryHasTheShapeOfMacOSs() throws {
        #expect(try icon("gauge.battery.full", 0.5).size.width == 25)
    }

    @Test(arguments: [(0.2, 4.0), (0.45, 10), (0.8, 18), (1, 22)])
    func theBatteryIsFullUpToItsCharge(charge: Double, edge: CGFloat) throws {
        let icon = try icon("gauge.battery.full", charge)
        #expect(icon.solid.contains(CGPoint(x: edge - 0.3, y: 6.5)))
        #expect(!icon.solid.contains(CGPoint(x: edge + 0.3, y: 6.5)))
        #expect(icon.faded.contains(CGPoint(x: edge + 0.3, y: 6.5)) == (charge < 1))
    }

    /// The tip is part of the charge: only a full battery has a full one.
    @Test func theTipIsFullLast() throws {
        let tip = CGPoint(x: 23.6, y: 6.5)
        #expect(try icon("gauge.battery.full", 1).solid.contains(tip))
        #expect(try icon("gauge.battery.full", 0.9).faded.contains(tip))
    }

    @Test(arguments: [
        "gauge.cpu", "gauge.gpu", "gauge.load", "gauge.memory", "gauge.temperature", "gauge.disk", "gauge.disk.volume",
        "gauge.battery.full", "gauge.battery.charging", "gauge.battery.plugged",
    ])
    func theIconFillsUpWithTheValue(name: String) throws {
        let shares = try [0, 0.25, 0.5, 0.75, 1].map { solidShare(try icon(name, $0)) }
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 < $1 }, "\(shares)")
        #expect(shares.last == 1)
    }

    /// At both ends nothing is left of the other part, not even an edge without any width.
    @Test(arguments: [
        "gauge.battery.full", "gauge.memory", "gauge.load", "gauge.temperature", "gauge.gpu", "gauge.cpu",
    ])
    func aFullIconHasNoFadedPart(name: String) throws {
        #expect(try icon(name, 1).faded.isEmpty)
    }

    @Test(arguments: ["gauge.battery.full", "gauge.memory"])
    func anEmptyIconHasNoSolidPart(name: String) throws {
        #expect(try icon(name, 0).solid.isEmpty)
    }

    /// 1% of a 5-point window would round to nothing, which says 0%.
    @Test(arguments: ["gauge.cpu", "gauge.gpu", "gauge.load", "gauge.memory", "gauge.disk", "gauge.battery.full"])
    func aSmallValueIsSeen(name: String) throws {
        #expect(try solidShare(icon(name, 0.01)) > solidShare(icon(name, 0)))
    }

    @Test(arguments: all)
    func aValueOutOfRangeDrawsTheNearestLevel(name: String) throws {
        #expect(try icon(name, 1.7, 1.7) == icon(name, 1, 1))
        #expect(try icon(name, -3, -3) == icon(name, 0, 0))
        #expect(try icon(name, .nan, .nan) == icon(name, 0, 0))
        #expect(try icon(name, .infinity, .infinity) == icon(name, 0, 0))
        #expect(try icon(name, nil, nil) == icon(name, 0, 0))
    }

    /// Two readings that look alike give the same drawing, so the label has nothing to redraw.
    @Test func aChangeTooSmallToSeeChangesNothing() throws {
        #expect(try icon("gauge.cpu", 0.50) == icon("gauge.cpu", 0.52))
        #expect(try icon("gauge.battery.full", 0.80) == icon("gauge.battery.full", 0.82))
    }

    // MARK: - Marks

    /// A bolt and a plug stand free: a gap of the menu bar's own colour is all around them.
    @Test(arguments: ["gauge.battery.charging", "gauge.battery.plugged"], [0.1, 0.5, 1])
    func theMarkOnTheBatteryStandsFree(name: String, charge: Double) throws {
        let icon = try icon(name, charge)
        let middle = points(of: icon).filter { (6.1...6.2).contains($0.y) && (1...20).contains($0.x) }
        // From the left: body, gap, mark, gap, body.
        let drawn = middle.sorted { $0.x < $1.x }.map { icon.solid.contains($0) || icon.faded.contains($0) }
        let changes = zip(drawn, drawn.dropFirst()).filter { $0 != $1 }.count
        #expect(changes == 4, "\(changes)")
        // The mark itself is solid at any charge.
        #expect(icon.solid.contains(CGPoint(x: 11, y: 6.5)))
        // It stands out of the body a little, above and below.
        let bounds = icon.solid.boundingRect
        #expect(bounds.minY < Self.body.lowerBound && bounds.maxY > Self.body.upperBound)
    }

    /// The arrow of a direction with next to no traffic is faded.
    @Test func anIdleArrowIsFaded() throws {
        let down = CGPoint(x: 4, y: 6.5)
        let upward = CGPoint(x: 11, y: 6.5)
        let downloading = try icon("gauge.network", 0.6, 0.01)
        #expect(downloading.solid.contains(down) && downloading.faded.contains(upward))
        let uploading = try icon("gauge.network", 0, 0.4)
        #expect(uploading.faded.contains(down) && uploading.solid.contains(upward))
        let both = try icon("gauge.network", 1, 1)
        #expect(both.faded.isEmpty)
    }

    @Test(arguments: unchanging)
    func theseShowNoLevel(name: String) throws {
        #expect(try icon(name, 0) == icon(name, 1))
        #expect(try icon(name, 0).faded.isEmpty)
    }

    /// As a sign for a module or an item, on a tile or in a row, an icon is solid; the dial's
    /// needle stands where a needle can be seen.
    @Test(arguments: all)
    func asASignTheIconIsSolid(name: String) throws {
        let sign = try #require(GaugeIcon.sign(name))
        #expect(sign.faded.isEmpty == (name != "gauge.load"))
    }

    /// "A closed lock while a VPN is connected, an open one, dimmed, while not", says the item.
    @Test func theOpenLockIsAnotherDrawing() throws {
        #expect(try icon("gauge.vpn") != icon("gauge.vpn.off"))
    }
}
