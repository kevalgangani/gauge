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

    /// How wide Quick Look can be on the left of `queue`; nil where it wouldn't reach that, or has too little room. It
    /// lies over the queue then, until it closes.
    private static func width(beside queue: CGRect?, in visible: CGRect) -> CGFloat? {
        let height = aboveCards(in: visible)
        guard let queue, visible.intersects(queue), height.contains(queue.minY) || height.contains(queue.maxY) else {
            return nil
        }
        let width = queue.minX - gap - visible.minX - inset
        return width < leastWidth ? nil : width
    }

    /// How large Quick Look may be. `queue` is where the queue lies if it is open, as long as it can get.
    static func mostForQuickLook(in visible: CGRect, beside queue: CGRect? = nil) -> CGSize {
        let room = aboveCards(in: visible)
        return CGSize(
            width: min((visible.width * 0.8).rounded(.down), width(beside: queue, in: visible) ?? .infinity),
            height: min((visible.height * 0.8).rounded(.down), room.upperBound - room.lowerBound))
    }

    /// Where a Quick Look of `size` lies: right above the panel, and in the middle of it, or as far to the left of that
    /// as `queue` needs.
    static func quickLook(_ size: CGSize, in visible: CGRect, beside queue: CGRect? = nil) -> CGRect {
        let frame = CGRect(
            x: (visible.midX - size.width / 2).rounded(), y: aboveCards(in: visible).lowerBound, width: size.width,
            height: size.height)
        guard let queue, width(beside: queue, in: visible) != nil, frame.maxY + gap > queue.minY else { return frame }
        return frame.offsetBy(dx: min(0, queue.minX - gap - frame.maxX), dy: 0)
    }
}
