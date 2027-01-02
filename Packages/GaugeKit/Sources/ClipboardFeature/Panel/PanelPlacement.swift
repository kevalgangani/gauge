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

    /// The top left corner of a menu of `size` that opens at `point`, so that all of it is in `visible`. It is moved up
    /// where there is too little room below. `isMirrored`: whether it lies to the left of the point.
    static func menuCorner(for size: CGSize, at point: CGPoint, in visible: CGRect, isMirrored: Bool) -> CGPoint {
        // macOS keeps a menu this far from the Dock. Nearer, it cuts it off.
        let top = max(point.y, visible.minY + 8 + size.height)
        return CGPoint(x: isMirrored ? point.x - size.width : point.x, y: min(top, max(point.y, visible.maxY)))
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

    /// How much nearer the other side of the queue has to be before Quick Look goes there. Otherwise it would go back
    /// and forth while the user holds the queue in the middle.
    private static let loyalty: CGFloat = 20

    /// From where to where Quick Look can lie beside `queue`: on the side with more room, which is the nearer one from
    /// the middle, or still on that of `now`, where it lies already. Nil where it wouldn't reach the queue, or neither
    /// side is wide enough. It covers the queue then, until it closes.
    private static func room(
        beside queue: CGRect?, in visible: CGRect, now: CGRect?
    ) -> ClosedRange<CGFloat>? {
        let height = aboveCards(in: visible)
        guard let queue, visible.intersects(queue), queue.minY - gap < height.upperBound,
            queue.maxY + gap > height.lowerBound
        else { return nil }
        let (start, end) = (visible.minX + inset, visible.maxX - inset)
        let (left, right) = (queue.minX - gap - start, end - queue.maxX - gap)
        let lead = now.map { $0.midX < queue.midX ? loyalty : -loyalty } ?? 0
        let isLeft = right < leastWidth || left >= leastWidth && left + lead >= right
        guard (isLeft ? left : right) >= leastWidth else { return nil }
        return isLeft ? start...start + left : end - right...end
    }

    /// How large Quick Look may be. `queue` is where the queue lies if it is open, as long as it can get, and `now`
    /// where Quick Look lies if it is open.
    static func mostForQuickLook(in visible: CGRect, beside queue: CGRect? = nil, now: CGRect? = nil) -> CGSize {
        let height = aboveCards(in: visible)
        let width = room(beside: queue, in: visible, now: now).map { $0.upperBound - $0.lowerBound }
        return CGSize(
            width: min((visible.width * 0.8).rounded(.down), width ?? .infinity),
            height: min((visible.height * 0.8).rounded(.down), height.upperBound - height.lowerBound))
    }

    /// Where a Quick Look of `size` lies: right above the panel, and in the middle of it, or as far to the side of that
    /// as `queue` needs.
    static func quickLook(
        _ size: CGSize, in visible: CGRect, beside queue: CGRect? = nil, now: CGRect? = nil
    ) -> CGRect {
        let frame = CGRect(
            x: (visible.midX - size.width / 2).rounded(), y: aboveCards(in: visible).lowerBound, width: size.width,
            height: size.height)
        guard let queue, frame.insetBy(dx: -gap, dy: -gap).intersects(queue),
            let room = room(beside: queue, in: visible, now: now), room.upperBound - room.lowerBound >= size.width
        else { return frame }
        let start = min(max(frame.minX, room.lowerBound), room.upperBound - size.width)
        return frame.offsetBy(dx: start - frame.minX, dy: 0)
    }
}
