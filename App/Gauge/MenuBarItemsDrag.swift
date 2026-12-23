import CoreGraphics
import GaugeUI

/// How the Menu Bar Items editor reads a drag. The editor tracks every drag itself, from the
/// point where it began, so hiding the dragged Shown tile can't cancel the gesture (a gesture
/// on the tile would end with it, and the drag would stay stuck on screen).
enum MenuBarItemsDrag {
    /// What kind of tile is being dragged.
    enum Kind: Equatable {
        /// An item already in the menu bar.
        case shownItem
        /// A style (or a spacer) from Available.
        case availableStyle
    }

    /// What letting go does.
    enum Outcome: Equatable {
        case move(index: Int)
        case add(index: Int)
        case remove
        case nothing
    }

    /// The key of the tile under `point`, or nil when the press is between tiles.
    static func tile(at point: CGPoint, in tiles: [(key: String, frame: CGRect)]) -> String? {
        tiles.first { $0.frame.contains(point) }?.key
    }

    /// Whether `point` is on the Shown strip, or within `slop` of it.
    static func isOverShown(_ point: CGPoint, shownStrip: CGRect, slop: CGFloat) -> Bool {
        shownStrip.insetBy(dx: -slop, dy: -slop).contains(point)
    }

    /// What letting go of a `kind` tile at `point` does. On Shown, a Shown item moves and a
    /// style is added, at the place among `shownFrames` (the other Shown tiles) it was
    /// dropped. Anywhere else a Shown item is removed and a style is ignored.
    static func outcome(
        of kind: Kind, at point: CGPoint, shownStrip: CGRect, slop: CGFloat, shownFrames: [CGRect]
    ) -> Outcome {
        guard isOverShown(point, shownStrip: shownStrip, slop: slop) else {
            return kind == .shownItem ? .remove : .nothing
        }
        let index = StripDrop.index(at: point, frames: shownFrames)
        return kind == .shownItem ? .move(index: index) : .add(index: index)
    }
}
