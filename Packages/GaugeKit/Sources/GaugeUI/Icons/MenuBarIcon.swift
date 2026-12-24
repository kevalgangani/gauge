import SwiftUI
import os

/// One of Gauge's solid menu bar icons, drawn for a level: the battery is as full as the
/// charge, the chip's window as high as the load. What is beyond the level stays, faded.
///
/// The icons are drawn in points on a canvas ``height`` points high. Their bodies are the 11
/// points from 1 to 12: the digits beside them are 9 high, so an icon is one point higher above
/// and one below. They begin and end on whole points, so they are sharp on displays that aren't
/// Retina too. Pins, a bolt, a bulb or a round face may stand out by 1.
///
/// The coloured tiles of Settings and the dropdowns' rows have the outlines of ``GaugeIcon``.
struct MenuBarIcon: Equatable, Sendable {
    /// What is drawn at full strength.
    let solid: Path
    /// What is drawn at ``fadedOpacity``. It shares no point with ``solid``.
    let faded: Path
    /// The canvas, exactly as wide as the drawing.
    let size: CGSize

    init(width: CGFloat, solid: Path, faded: Path = Path()) {
        self.solid = solid
        self.faded = faded
        self.size = CGSize(width: width, height: Self.height)
    }

    static let height: CGFloat = 13
    /// How far down the canvas the baseline of the text beside it is.
    static let baseline: CGFloat = 11
    static let fadedOpacity = 0.38

    /// How to draw an icon, and which levels look different.
    struct Drawing: Sendable {
        /// The step to draw for a level between 0 and 1.
        let step: @Sendable (Double) -> Int
        let draw: @Sendable (_ first: Int, _ second: Int) -> MenuBarIcon

        /// An icon with one look for every value.
        static func fixed(_ draw: @escaping @Sendable () -> MenuBarIcon) -> Drawing {
            Drawing(step: { _ in 0 }, draw: { _, _ in draw() })
        }

        /// An icon that fills in `count` steps. Any value above 0 fills at least one.
        static func filling(in count: Int, _ draw: @escaping @Sendable (Int) -> MenuBarIcon) -> Drawing {
            Drawing(
                step: { $0 > 0 ? max(1, Int(($0 * Double(count)).rounded())) : 0 },
                draw: { first, _ in draw(first) })
        }
    }

    /// The icon `name` at `level` (0...1; no value, or one that isn't a number, is 0), or nil when
    /// Gauge has no solid icon of that name. `secondLevel` is for icons that show two values:
    /// download and upload.
    static func named(_ name: String, level: Double?, secondLevel: Double? = nil) -> MenuBarIcon? {
        guard let drawing = drawings[name] else { return nil }
        let key = Key(name: name, first: drawing.step(clamped(level)), second: drawing.step(clamped(secondLevel)))
        if let known = drawn.withLock({ $0[key] }) { return known }
        let icon = drawing.draw(key.first, key.second)
        drawn.withLock { $0[key] = icon }
        return icon
    }

    private static func clamped(_ level: Double?) -> Double {
        guard let level, level.isFinite else { return 0 }
        return min(max(level, 0), 1)
    }

    private struct Key: Hashable {
        let name: String
        let first: Int
        let second: Int
    }

    /// Every icon drawn so far: at most a few dozen steps of the ones in use.
    private static let drawn = OSAllocatedUnfairLock<[Key: MenuBarIcon]>(initialState: [:])
}

/// A ``MenuBarIcon`` in the foreground style, `scale` times its size.
struct MenuBarIconView: View {
    let icon: MenuBarIcon
    let scale: CGFloat

    var body: some View {
        let scaling = CGAffineTransform(scaleX: scale, y: scale)
        ZStack {
            icon.faded.applying(scaling).opacity(MenuBarIcon.fadedOpacity)
            icon.solid.applying(scaling)
        }
        .frame(width: icon.size.width * scale, height: icon.size.height * scale)
    }
}
