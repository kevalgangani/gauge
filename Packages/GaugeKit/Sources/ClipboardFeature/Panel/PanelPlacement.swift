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

    /// How large Quick Look may be.
    static func mostForQuickLook(in visible: CGRect) -> CGSize {
        let room = aboveCards(in: visible)
        return CGSize(
            width: (visible.width * 0.8).rounded(.down),
            height: min((visible.height * 0.8).rounded(.down), room.upperBound - room.lowerBound))
    }

    /// Where a Quick Look of `size` lies: right above the panel, and in the middle of it.
    static func quickLook(_ size: CGSize, in visible: CGRect) -> CGRect {
        CGRect(
            x: (visible.midX - size.width / 2).rounded(), y: aboveCards(in: visible).lowerBound, width: size.width,
            height: size.height)
    }
}
