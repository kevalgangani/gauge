import CoreGraphics

/// Where the panel lies on a screen.
enum PanelPlacement {
    /// How far it is from the edges, and from the Dock.
    private static let inset: CGFloat = 14
    private static let height: CGFloat = 338

    /// Along the bottom of `visible`, the part of a screen that neither the menu bar nor the Dock takes. It is lower
    /// where there isn't room for all of it.
    static func frame(in visible: CGRect) -> CGRect {
        CGRect(
            x: visible.minX + inset, y: visible.minY + inset, width: max(0, visible.width - 2 * inset),
            height: max(0, min(height, visible.height - 2 * inset)))
    }

    /// Between the panel and Quick Look.
    private static let gap: CGFloat = 10
    /// The top row of the panel, which Quick Look may cover where there is little room. The cards begin below it.
    private static let row: CGFloat = 52

    /// Where Quick Look may lie: over the panel and never over its cards.
    private static func aboveCards(in visible: CGRect) -> ClosedRange<CGFloat> {
        let (panel, top) = (frame(in: visible), visible.maxY - inset)
        let isLow = top - panel.maxY - gap < 240
        let bottom = min(panel.maxY + (isLow ? -row : gap), top)
        return bottom...top
    }

    /// What Quick Look needs beside the queue to go there.
    private static let leastWidth: CGFloat = 360

    /// From where to where Quick Look can lie on the left and on the right of `queue`, where that is wide enough. None
    /// where it wouldn't reach the queue, or has too little room. It covers the queue then, until it closes.
    private static func rooms(beside queue: CGRect?, in visible: CGRect) -> [ClosedRange<CGFloat>] {
        let height = aboveCards(in: visible)
        guard let queue, visible.intersects(queue), queue.minY - gap < height.upperBound,
            queue.maxY + gap > height.lowerBound
        else { return [] }
        let (left, right) = (visible.minX + inset, visible.maxX - inset)
        return [(left, queue.minX - gap), (queue.maxX + gap, right)]
            .filter { $0.1 - $0.0 >= leastWidth }.map { $0.0...$0.1 }
    }

    /// How large Quick Look may be. `queue` is where the queue lies if it is open, as long as it can get.
    static func mostForQuickLook(in visible: CGRect, beside queue: CGRect? = nil) -> CGSize {
        let room = aboveCards(in: visible)
        let widest = rooms(beside: queue, in: visible).map { $0.upperBound - $0.lowerBound }.max()
        return CGSize(
            width: min((visible.width * 0.8).rounded(.down), widest ?? .infinity),
            height: min((visible.height * 0.8).rounded(.down), room.upperBound - room.lowerBound))
    }

    /// Where a Quick Look of `size` lies: right above the panel, and in the middle of it, or as far to the side of that
    /// as `queue` needs.
    static func quickLook(_ size: CGSize, in visible: CGRect, beside queue: CGRect? = nil) -> CGRect {
        let frame = CGRect(
            x: (visible.midX - size.width / 2).rounded(), y: aboveCards(in: visible).lowerBound, width: size.width,
            height: size.height)
        guard let queue, frame.insetBy(dx: -gap, dy: -gap).intersects(queue) else { return frame }
        let ways = rooms(beside: queue, in: visible).filter { $0.upperBound - $0.lowerBound >= size.width }
            .map { min(max(frame.minX, $0.lowerBound), $0.upperBound - size.width) - frame.minX }
        return frame.offsetBy(dx: ways.min { abs($0) < abs($1) } ?? 0, dy: 0)
    }
}
