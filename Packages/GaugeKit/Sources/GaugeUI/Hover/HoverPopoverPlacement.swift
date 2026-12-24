import AppKit

/// Where a hover popover goes: beside the dropdown, its arrow on the dropdown's edge level
/// with the anchor, on the right when it fits, like a submenu.
public enum HoverPopoverPlacement {
    /// Room a popover needs beyond its content: its arrow and margins.
    public static let popoverAllowance: CGFloat = 24
    /// How far beyond the rect it points at NSPopover draws its arrow's tip on the left, in
    /// points.
    public static let leftArrowTipInset: CGFloat = 2
    /// The same on the right, in points.
    public static let rightArrowTipInset: CGFloat = 1

    /// The dropdown edge to open on: the right, unless a popover `width` wide wouldn't fit
    /// there on `screen` (its visible frame); then the left. When neither
    /// fits, the side with more room, so the popover never covers the dropdown.
    public static func edge(width: CGFloat, dropdown: CGRect, screen: CGRect) -> NSRectEdge {
        let needed = width + popoverAllowance
        let roomLeft = dropdown.minX - screen.minX
        let roomRight = screen.maxX - dropdown.maxX
        if roomRight >= needed { return .maxX }
        return roomLeft >= needed || roomLeft > roomRight ? .minX : .maxX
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
