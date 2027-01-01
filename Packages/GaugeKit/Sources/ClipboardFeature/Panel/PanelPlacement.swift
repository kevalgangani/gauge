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
}
