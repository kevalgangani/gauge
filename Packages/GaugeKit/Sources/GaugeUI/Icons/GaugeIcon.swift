import SwiftUI
import os

/// One of Gauge's own icons, named `gauge.<what>` (``drawings``). They are solid, like macOS's in
/// the menu bar, and drawn for a level: the battery is as full as the charge, the chip's window as
/// high as the load. What is beyond the level stays, faded. Any other name is an SF Symbol.
///
/// The icons are drawn in points on a canvas ``height`` points high. Their bodies are the 11
/// points from 1 to 12: the digits beside them are 9 high, so an icon is one point higher above
/// and one below. They begin and end on whole points, so they are sharp on displays that aren't
/// Retina too. Pins, a bolt, a bulb or a round face may stand out by 1.
///
/// Where an icon only stands for something, on a tile or in a dropdown's row, it is a ``sign(_:)``.
struct GaugeIcon: Equatable, Sendable {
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

    /// Whether `name` is one of Gauge's own icons rather than an SF Symbol.
    static func isGaugeIcon(_ name: String) -> Bool { drawings[name] != nil }

    /// The icon `name` without a value, as a sign for a module or an item: at most 17 points wide, and an odd
    /// number of points on both sides, so that it stands in the exact middle of a ``SidebarIcon``. All of it
    /// is solid; the dial's needle is a little short of its end, where it looks like one. SF Symbols with a
    /// sign of their own have it for both their outlined and their filled name.
    static func sign(_ name: String) -> GaugeIcon? {
        if let sign = signs[name.hasSuffix(".fill") ? String(name.dropLast(5)) : name] { return sign() }
        return named(name, level: name == "gauge.load" ? 0.7 : 1, secondLevel: 1)
    }

    /// How to draw an icon, and which levels look different.
    struct Drawing: Sendable {
        /// The step to draw for a level between 0 and 1.
        let step: @Sendable (Double) -> Int
        let draw: @Sendable (_ first: Int, _ second: Int) -> GaugeIcon

        /// An icon with one look for every value.
        static func fixed(_ draw: @escaping @Sendable () -> GaugeIcon) -> Drawing {
            Drawing(step: { _ in 0 }, draw: { _, _ in draw() })
        }

        /// An icon that fills in `count` steps. Any value above 0 fills at least one.
        static func filling(in count: Int, _ draw: @escaping @Sendable (Int) -> GaugeIcon) -> Drawing {
            Drawing(
                step: { $0 > 0 ? max(1, Int(($0 * Double(count)).rounded())) : 0 },
                draw: { first, _ in draw(first) })
        }
    }

    /// The icon `name` at `level` (0...1; no value, or one that isn't a number, is 0), or nil when
    /// Gauge has no solid icon of that name. `secondLevel` is for icons that show two values:
    /// download and upload.
    static func named(_ name: String, level: Double?, secondLevel: Double? = nil) -> GaugeIcon? {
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
    private static let drawn = OSAllocatedUnfairLock<[Key: GaugeIcon]>(initialState: [:])
}

/// A symbol by name as a sign, on a tile or in a row: one of Gauge's own in its own size, never scaled to
/// fit, or else the SF Symbol of that name, filled where it can be and as high as Gauge's.
///
/// Its frame is the drawing's, without any space of its own, so a container that centres it centres what
/// one sees.
public struct GaugeSymbol: View {
    let name: String
    let scale: CGFloat

    /// Creates the symbol `name`, `scale` times its size.
    public init(_ name: String, scale: CGFloat = 1) {
        self.name = name
        self.scale = scale
    }

    public var body: some View {
        if let icon = GaugeIcon.sign(name) {
            let ink = CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
            GaugeIconView(icon: icon, scale: scale).frame(width: ink.width, height: ink.height)
        } else if let symbol = SystemSymbol.named(name) {
            symbol.view(fitting: CGSize(width: 17 * scale, height: GaugeIcon.height * scale))
        }
    }
}

/// A ``GaugeIcon`` in the foreground style, `scale` times its size.
struct GaugeIconView: View {
    let icon: GaugeIcon
    let scale: CGFloat

    var body: some View {
        let scaling = CGAffineTransform(scaleX: scale, y: scale)
        ZStack {
            icon.faded.applying(scaling).opacity(GaugeIcon.fadedOpacity)
            icon.solid.applying(scaling)
        }
        .frame(width: icon.size.width * scale, height: icon.size.height * scale)
    }
}
