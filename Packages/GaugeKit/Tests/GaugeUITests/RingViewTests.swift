import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// How the parts of a ring share the circle.
@Suite struct RingLayoutTests {
    private func parts(_ fractions: [Double]) -> [RingPart] {
        fractions.map { RingPart(fraction: $0, color: .blue) }
    }

    private func lengths(_ fractions: [Double]) -> [Double] {
        RingLayout.segments(parts(fractions)).map { (($0.end - $0.start) * 1e6).rounded() / 1e6 }
    }

    @Test func lengthsAreTheSharesAndTheRestIsASegmentOfItsOwn() {
        #expect(lengths([0.44, 0.11, 0.24]) == [0.44, 0.11, 0.24, 0.21])
        #expect(RingLayout.segments(parts([0.44, 0.11, 0.24])).map(\.isRest) == [false, false, false, true])
    }

    @Test(arguments: [
        [0.08, 0.16], [0.001], [0.001, 0.5], [0.999, 0.001], [0.5, 0.5], [0.6, 0.7, 0.2], [1.7], [0.997, 0.001],
        [-0.3, .nan, 0.5], [0], [], [0.001, 0.001, 0.001, 0.996], [0.3, 0.3, 0.399], [4.0 / 14, 10.0 / 14],
        Array(repeating: 0.02, count: 50),
    ])
    func theSegmentsFillTheCircle(_ fractions: [Double]) {
        let segments = RingLayout.segments(parts(fractions))
        #expect(segments.first?.start == 0)
        #expect(segments.last?.end == 1)
        for (segment, next) in zip(segments, segments.dropFirst()) {
            #expect(segment.end == next.start)
            #expect(segment.end > segment.start)
        }
    }

    @Test func aTinyShareIsStillDrawnInItsPlace() throws {
        let colors: [Color] = [.red, .orange, .blue]
        let segments = RingLayout.segments(
            zip([0.3, 0.001, 0.2], colors).map { RingPart(fraction: $0, color: $1) })
        #expect(segments.map(\.color) == [.red, .orange, .blue, nil])
        #expect(segments[1].end - segments[1].start >= RingLayout.minimumShare - 1e-9)
        // The room comes from the rest, so the other parts keep their true length.
        #expect(abs(segments[0].end - 0.3) < 1e-9)
        #expect(abs(segments[2].end - segments[2].start - 0.2) < 1e-9)
    }

    @Test func withoutARestTheLargerPartsGiveTheRoom() {
        let result = lengths([0.999, 0.001])
        #expect(result == [1 - RingLayout.minimumShare, RingLayout.minimumShare])
    }

    @Test func nothingAndEverythingAreClosedRings() {
        for fractions in [[], [0], [1], [1.7]] as [[Double]] {
            let segments = RingLayout.segments(parts(fractions))
            #expect(segments.count == 1)
            #expect(segments.first.map { $0.start == 0 && $0.end == 1 } == true)
        }
        #expect(RingLayout.segments(parts([1])).first?.isRest == false)
        #expect(RingLayout.segments(parts([0])).first?.isRest == true)
        // It reads "100%", so no sliver of rest contradicts it.
        #expect(RingLayout.segments(parts([0.997])).count == 1)
    }

    /// One part's rest is a pale version of it; several parts leave a neutral rest.
    @Test func theRestTakesTheColourOfASinglePart() {
        #expect(RingLayout.segments(parts([0.62])).last?.color == .blue)
        #expect(RingLayout.segments(parts([0])).last?.color == .blue)
        #expect(RingLayout.segments(parts([0.4, 0.2])).last?.color == nil)
        #expect(RingLayout.segments([]).last?.color == nil)
    }

    @Test func theFillIsClamped() {
        let fills = [0.42, 0, 1, -1, 7, .nan].map { RingPart(fraction: 0.1, color: .blue, fill: $0) }
        #expect(RingLayout.segments(fills).filter { !$0.isRest }.map(\.fill) == [0.42, 0, 1, 0, 1, 0])
        #expect(RingPart(fraction: 0.5, color: .blue).fill == 1)
    }
}

/// The outline of one segment.
@Suite struct RingSegmentShapeTests {
    private static let rect = CGRect(x: 0, y: 0, width: 92, height: 92)

    private func shape(_ start: Double, _ end: Double, fill: Double = 1) -> RingSegmentShape {
        RingSegmentShape(start: start, end: end, fill: fill)
    }

    /// A point `turn` of the way round from the top, `radius` from the middle.
    private func point(_ turn: Double, _ radius: Double, aside: Double = 0) -> CGPoint {
        let angle = turn * 2 * .pi - .pi / 2
        return CGPoint(
            x: 46 + radius * cos(angle) - aside * sin(angle), y: 46 + radius * sin(angle) + aside * cos(angle))
    }

    @Test func aSegmentCoversItsSpanBetweenItsRadii() {
        let path = shape(0.1, 0.4).path(in: Self.rect)
        for turn in [0.12, 0.25, 0.38] {
            #expect(path.contains(point(turn, 30)))
            #expect(path.contains(point(turn, 45)))
            #expect(!path.contains(point(turn, 28)))
            #expect(!path.contains(point(turn, 46.5)))
        }
        #expect(!path.contains(point(0.05, 37)))
        #expect(!path.contains(point(0.6, 37)))
        #expect(!path.contains(CGPoint(x: 46, y: 46)))
    }

    /// Half the gap on each side, the same near the inner and the outer edge.
    @Test func gapsAreEquallyWideFromInsideToOutside() {
        let path = shape(0.1, 0.6).path(in: Self.rect)
        let half = 92 * RingSegmentShape.gapRatio / 2
        for radius in [34.0, 37, 41] {
            #expect(!path.contains(point(0.1, radius, aside: half - 0.2)))
            #expect(path.contains(point(0.1, radius, aside: half + 0.2)))
            #expect(!path.contains(point(0.6, radius, aside: 0.2 - half)))
            #expect(path.contains(point(0.6, radius, aside: -half - 0.2)))
        }
    }

    @Test func aWholeTurnIsClosed() {
        for fill in [1, 0.3] {
            let path = shape(0, 1, fill: fill).path(in: Self.rect)
            for turn in [0, 0.001, 0.25, 0.5, 0.999] { #expect(path.contains(point(turn, 30.5))) }
            #expect(!path.contains(CGPoint(x: 46, y: 46)))
        }
    }

    /// The corners of a short segment shrink until they fit side by side.
    @Test(arguments: [50.0, 92], [RingLayout.minimumShare, 0.04, 0.08, 0.5, 0.99])
    func cornersNeverCross(diameter: Double, share: Double) {
        let outer = diameter / 2
        let inner = outer * RingSegmentShape.innerRatio
        let half = diameter * RingSegmentShape.gapRatio / 2
        let corner = RingSegmentShape.corner(
            outer: outer, inner: inner, halfGap: half, sweep: share * 2 * .pi, wanted: diameter * 0.045)
        #expect(corner > 0.3 && corner <= diameter * 0.045)
        for radius in [inner + corner, outer - corner] {
            #expect(2 * asin((half + corner) / radius) <= min(share * 2 * .pi, .pi) + 1e-9)
        }
    }

    @Test func theFillGrowsFromTheInnerEdge() {
        let path = shape(0.1, 0.4, fill: 0.5).path(in: Self.rect)
        #expect(path.contains(point(0.25, 30)))
        #expect(path.contains(point(0.25, 37)))
        #expect(!path.contains(point(0.25, 38.5)))
        #expect(!path.contains(point(0.25, 28)))
    }

    @Test func aSmallFillKeepsAThicknessThatCanBeSeen() {
        #expect(RingSegmentShape.thickness(17, fill: 0.01) == 2.6)
        #expect(RingSegmentShape.thickness(17, fill: 0.5) == 8.5)
        #expect(RingSegmentShape.thickness(17, fill: 1) == 17)
        #expect(RingSegmentShape.thickness(17, fill: 0) == 0)
        #expect(shape(0.1, 0.4, fill: 0).path(in: Self.rect).isEmpty)
    }
}

@Suite @MainActor struct RingViewTests {
    private static let cores = [
        RingPart(fraction: 4.0 / 14, color: .teal, fill: 0.42), RingPart(fraction: 10.0 / 14, color: .blue, fill: 0.17),
    ]

    private func ring(_ parts: [RingPart], value: String? = "", isAvailable: Bool = true) -> RingView {
        RingView(parts: parts, valueText: value, label: "CPU load", isAvailable: isAvailable)
    }

    @Test func theRingIsSmallerInASummary() {
        #expect(NSHostingView(rootView: ring(Self.cores)).fittingSize == CGSize(width: 92, height: 92))
        let small = ring(Self.cores).environment(\.isDropdownSummary, true)
        #expect(NSHostingView(rootView: small).fittingSize == CGSize(width: 50, height: 50))
    }

    @Test func voiceOverReadsTheMiddleNumber() async throws {
        func spoken(_ view: RingView) async throws -> [String] {
            try await AccessibilityTree(view).elements().map(\.spoken)
        }
        #expect(try await spoken(ring(Self.cores, value: "24%")) == ["CPU load, 24%"])
        #expect(try await spoken(ring([], value: nil)) == ["CPU load, No data"])
        #expect(try await spoken(ring(Self.cores, value: "24%", isAvailable: false)) == ["CPU load, No data"])
        #expect(try await spoken(ring([], value: "")) == ["CPU load, Loading"])
    }

    /// How wide the text in the middle of a ring is drawn, in points. The empty track is too faint
    /// to count.
    private func textWidth(_ value: String, isSummary: Bool) throws -> Double {
        let view = ring([], value: value).environment(\.isDropdownSummary, isSummary)
        let side = isSummary ? 50 : 92
        let image = try #require(
            ViewRenderer.image(of: view, width: CGFloat(side), height: CGFloat(side), isDark: false))
        let rows = side * 3 / 10..<side * 7 / 10
        let columns = try #require(image.drawnColumns(in: 0...(side - 1), rows: rows, above: 0.5))
        return Double(columns.upperBound - columns.lowerBound) + 1
    }

    /// The most the value may take: three quarters of the hole, so it stays clear of the ring.
    private func room(isSummary: Bool) -> Double {
        (isSummary ? 50 : 92) * RingSegmentShape.innerRatio * 0.75
    }

    @Test(arguments: [false, true], ["24%", "100%", "12:41", "42 min"])
    func theValueKeepsClearOfTheRing(isSummary: Bool, value: String) throws {
        #expect(try textWidth(value, isSummary: isSummary) <= room(isSummary: isSummary) + 1)
    }

    /// A long value shrinks only as far as it must.
    @Test(arguments: ["100%", "42 min"])
    func aLongValueFillsItsRoom(value: String) throws {
        #expect(try textWidth(value, isSummary: false) >= room(isSummary: false) - 4)
    }

    @Test(arguments: [false, true])
    func aShortValueKeepsItsSize(isSummary: Bool) throws {
        let side: CGFloat = isSummary ? 50 : 92
        let alone = Text(verbatim: "24%")
            .font(.system(size: side * 0.2, weight: .bold, design: .rounded))
            .monospacedDigit()
            .frame(width: side, height: side)
        let image = try #require(ViewRenderer.image(of: alone, width: side, height: side, isDark: false))
        let columns = try #require(image.drawnColumns(in: 0...(Int(side) - 1), above: 0.5))
        let natural = Double(columns.upperBound - columns.lowerBound) + 1
        #expect(abs(try textWidth("24%", isSummary: isSummary) - natural) <= 1)
    }

    /// The columns and rows of the text in the hole, the unit's fainter ink included.
    private func textSize(_ value: String, unit: String?, isSummary: Bool) throws -> CGSize {
        let view = RingView(parts: [], valueText: value, unitText: unit, label: "CPU load")
            .environment(\.isDropdownSummary, isSummary)
        let side = isSummary ? 50 : 92
        let image = try #require(
            ViewRenderer.image(of: view, width: CGFloat(side), height: CGFloat(side), isDark: false))
        let columns = try #require(
            image.drawnColumns(in: 0...(side - 1), rows: side / 5..<side * 4 / 5, above: 0.3))
        let rows = try #require(
            (0..<side).filter { image.drawnColumns(in: 0...(side - 1), rows: $0..<($0 + 1), above: 0.3) != nil }
                .nilIfEmpty)
        return CGSize(width: columns.upperBound - columns.lowerBound + 1, height: CGFloat(rows.count))
    }

    @Test(arguments: [false, true])
    func aUnitIsASecondLineUnderTheValue(isSummary: Bool) throws {
        let alone = try textSize("42", unit: nil, isSummary: isSummary)
        let withUnit = try textSize("42", unit: "min", isSummary: isSummary)
        #expect(withUnit.height > alone.height * 1.4)
    }

    @Test(arguments: [false, true], [("42", "min"), ("4:40", "hours"), ("12:41", "minutes left")])
    func bothLinesKeepClearOfTheRing(isSummary: Bool, text: (String, String)) throws {
        let size = try textSize(text.0, unit: text.1, isSummary: isSummary)
        #expect(Double(size.width) <= room(isSummary: isSummary) + 1)
    }

    @Test func voiceOverReadsTheUnitWithTheValue() async throws {
        let view = RingView(parts: [], valueText: "4:40", unitText: "hours", label: "Time left")
        #expect(try await AccessibilityTree(view).elements().map(\.spoken) == ["Time left, 4:40 hours"])
    }

    /// The colour at a point of a ring on the dropdown's background.
    private func color(
        _ parts: [RingPart], atX x: Int, _ y: Int, isDark: Bool, contrast: ColorSchemeContrast = .standard
    ) throws -> NSColor {
        let view = ring(parts).background(Color(nsColor: .windowBackgroundColor))
            // The only way to set it: the public value is read-only and follows the Mac's setting.
            .environment(\._colorSchemeContrast, contrast)
        let image = try #require(ViewRenderer.image(of: view, width: 92, height: 92, isDark: isDark))
        let scale = image.pixelsWide / 92
        return try #require(image.colorAt(x: x * scale, y: y * scale)?.usingColorSpace(.sRGB))
    }

    private func luminance(_ color: NSColor) -> Double {
        func linear(_ value: CGFloat) -> Double {
            value <= 0.04045 ? Double(value) / 12.92 : pow((Double(value) + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent)
            + 0.0722 * linear(color.blueComponent)
    }

    private func ratio(_ first: NSColor, _ second: NSColor) -> Double {
        let (light, dark) = (max(luminance(first), luminance(second)), min(luminance(first), luminance(second)))
        return (light + 0.05) / (dark + 0.05)
    }

    /// The fill, its dimmed segment and the background have to be told apart, most of all with
    /// Increase Contrast.
    @Test(arguments: [false, true], [Color.blue, .teal, .orange, .green, .purple])
    func theFillStandsOutFromTheDimmedPart(isDark: Bool, tint: Color) throws {
        let parts = [RingPart(fraction: 1, color: tint, fill: 0.5)]
        func contrastRatios(_ contrast: ColorSchemeContrast) throws -> (fill: Double, dimmed: Double) {
            let fill = try color(parts, atX: 46 + 32, 46, isDark: isDark, contrast: contrast)
            let dimmed = try color(parts, atX: 46 + 42, 46, isDark: isDark, contrast: contrast)
            let background = try color(parts, atX: 46, 40, isDark: isDark, contrast: contrast)
            return (ratio(fill, dimmed), ratio(dimmed, background))
        }
        let standard = try contrastRatios(.standard)
        let increased = try contrastRatios(.increased)
        #expect(standard.fill > 1.7)
        // The least macOS and WCAG ask of two parts of a graphic.
        #expect(increased.fill >= 3)
        #expect(increased.dimmed > standard.dimmed)
    }

    /// Set GAUGE_RENDER_DIR to write rings-{light,dark}.png.
    @Test func rendersTheRings() throws {
        try ViewRenderer.write(RingPreviewData.rings, named: "rings", width: 340)
    }
}

extension Array {
    fileprivate var nilIfEmpty: Self? { isEmpty ? nil : self }
}
