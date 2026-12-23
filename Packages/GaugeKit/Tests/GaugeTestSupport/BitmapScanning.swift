import AppKit

/// Reads a picture in points, whatever its scale: its colours, and what a render test's view drew on
/// a clear background.
extension NSBitmapImageRep {
    /// The colour at a place in points from the top left, in sRGB.
    public func color(x: CGFloat, y: CGFloat) -> NSColor? {
        pixelColor(x: Int(x * scale), y: Int(y * scale))
    }

    /// The colour of a pixel, in sRGB. `colorAt(x:y:)` gives the parts as stored but calls them
    /// generic RGB, whatever the picture's colour space is.
    public func pixelColor(x: Int, y: Int) -> NSColor? {
        guard let stored = colorAt(x: x, y: y) else { return nil }
        let parts = [stored.redComponent, stored.greenComponent, stored.blueComponent, stored.alphaComponent]
        return NSColor(colorSpace: colorSpace, components: parts, count: parts.count).usingColorSpace(.sRGB)
    }

    /// Every pixel of these columns, row by row, to tell whether two pictures are alike there.
    public func colors(columns: Range<Int>) -> [NSColor?] {
        let pixels = Int(CGFloat(columns.lowerBound) * scale)..<Int(CGFloat(columns.upperBound) * scale)
        return (0..<pixelsHigh).flatMap { y in pixels.map { colorAt(x: $0, y: y) } }
    }

    private var scale: CGFloat { CGFloat(pixelsWide) / size.width }

    private func isDrawn(_ x: Int, _ y: Int, above alpha: CGFloat = 0.01) -> Bool {
        (colorAt(x: x, y: y)?.alphaComponent ?? 0) > alpha
    }

    /// The first and last point columns with something drawn among `columns`, in all rows or only in
    /// `rows`; nil when all are clear. A higher `alpha` leaves out faint backgrounds.
    public func drawnColumns(
        in columns: ClosedRange<Int>, rows: Range<Int>? = nil, above alpha: CGFloat = 0.01
    ) -> ClosedRange<CGFloat>? {
        let rows = rows.map { Int(CGFloat($0.lowerBound) * scale)..<Int(CGFloat($0.upperBound) * scale) }
        let pixels =
            Int(CGFloat(columns.lowerBound) * scale)..<min(Int(CGFloat(columns.upperBound + 1) * scale), pixelsWide)
        let drawn = pixels.filter { x in (rows ?? 0..<pixelsHigh).contains { isDrawn(x, $0, above: alpha) } }
        return points(drawn)
    }

    /// The first and last point rows with something drawn; nil when the picture is clear.
    public func drawnRows() -> ClosedRange<CGFloat>? {
        points((0..<pixelsHigh).filter { y in (0..<pixelsWide).contains { isDrawn($0, y) } })
    }

    /// The point rows that are drawn from edge to edge, as a dropdown's hairlines are.
    public var hairlineRows: [Int] {
        (0..<Int(size.height)).filter { y in
            [1, size.width / 3, size.width - 2].allSatisfy { (color(x: $0, y: CGFloat(y))?.alphaComponent ?? 0) > 0.02 }
        }
    }

    private func points(_ pixels: [Int]) -> ClosedRange<CGFloat>? {
        guard let first = pixels.first, let last = pixels.last else { return nil }
        return (CGFloat(first) / scale).rounded(.down)...(CGFloat(last) / scale).rounded(.down)
    }
}
