import AppKit

/// The side of the dropdown a hover popover opens on when it fits there.
public enum HoverPopoverSide: Sendable {
    case left
    case right
}

/// Where a hover popover goes: beside the dropdown, its arrow on the dropdown's edge level
/// with the anchor, on the preferred side when it fits.
public enum HoverPopoverPlacement {
    /// Room a popover needs beyond its content: its arrow and margins.
    public static let popoverAllowance: CGFloat = 24
    /// How far beyond the rect it points at NSPopover draws its arrow's tip on the left, in
    /// points.
    public static let leftArrowTipInset: CGFloat = 2
    /// The same on the right, in points.
    public static let rightArrowTipInset: CGFloat = 1

    /// The dropdown edge to open on: the preferred side, unless a popover `width` wide
    /// wouldn't fit there on `screen` (its visible frame); then the other side. When neither
    /// fits, the side with more room, so the popover never covers the dropdown.
    public static func edge(width: CGFloat, dropdown: CGRect, screen: CGRect, prefers side: HoverPopoverSide)
        -> NSRectEdge
    {
        let needed = width + popoverAllowance
        let roomLeft = dropdown.minX - screen.minX
        let roomRight = screen.maxX - dropdown.maxX
        switch (roomLeft >= needed, roomRight >= needed) {
        case (true, true): return side == .left ? .minX : .maxX
        case (true, false): return .minX
        case (false, true): return .maxX
        case (false, false): return roomLeft > roomRight ? .minX : .maxX
        }
    }

    /// What the popover points at, in the dropdown content's coordinates: the anchor's height
    /// across the content, inset by ``leftArrowTipInset`` and ``rightArrowTipInset``, so the
    /// arrow's tip lands on the dropdown's outline, neither short of it nor inside it.
    public static func positioningRect(anchor: CGRect, content: CGRect) -> CGRect {
        CGRect(
            x: content.minX + leftArrowTipInset, y: anchor.minY,
            width: content.width - leftArrowTipInset - rightArrowTipInset, height: anchor.height)
    }

    /// `view`'s bounds in screen coordinates.
    @MainActor public static func screenRect(of view: NSView) -> CGRect {
        guard let window = view.window else { return .zero }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }
}
