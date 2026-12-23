import AppKit

/// Finds what a render test's view drew on a clear background, in points.
extension NSBitmapImageRep {
    private var scale: CGFloat { CGFloat(pixelsWide) / size.width }

    private func isDrawn(_ x: Int, _ y: Int, above alpha: CGFloat = 0.01) -> Bool {
        (colorAt(x: x, y: y)?.alphaComponent ?? 0) > alpha
    }

    /// The first and last point columns with something drawn among `columns`, in all rows or only in
    /// `rows`; nil when all are clear. A higher `alpha` leaves out faint backgrounds.
    func drawnColumns(
        in columns: ClosedRange<Int>, rows: Range<Int>? = nil, above alpha: CGFloat = 0.01
    ) -> ClosedRange<CGFloat>? {
        let rows = rows.map { Int(CGFloat($0.lowerBound) * scale)..<Int(CGFloat($0.upperBound) * scale) }
        let pixels =
            Int(CGFloat(columns.lowerBound) * scale)..<min(Int(CGFloat(columns.upperBound + 1) * scale), pixelsWide)
        let drawn = pixels.filter { x in (rows ?? 0..<pixelsHigh).contains { isDrawn(x, $0, above: alpha) } }
        return points(drawn)
    }

    /// The first and last point rows with something drawn; nil when the picture is clear.
    func drawnRows() -> ClosedRange<CGFloat>? {
        points((0..<pixelsHigh).filter { y in (0..<pixelsWide).contains { isDrawn($0, y) } })
    }

    private func points(_ pixels: [Int]) -> ClosedRange<CGFloat>? {
        guard let first = pixels.first, let last = pixels.last else { return nil }
        return (CGFloat(first) / scale).rounded(.down)...(CGFloat(last) / scale).rounded(.down)
    }
}
