import SwiftUI

/// The icons, drawn for Gauge.
extension GaugeIcon {
    /// Every icon by its name.
    static let drawings: [String: Drawing] = [
        "gauge.cpu": .filling(in: 5, chip),
        "gauge.gpu": .filling(in: 24, graphicsCard),
        "gauge.load": .filling(in: 20, dial),
        "gauge.memory": .filling(in: 19, memoryModule),
        "gauge.temperature": .filling(in: 7, thermometer),
        "gauge.fans": .fixed(fan),
        // A direction with less than a twentieth of the recent peak is at rest.
        "gauge.network": Drawing(step: { $0 < 0.05 ? 0 : 1 }, draw: { arrows(down: $0 > 0, upward: $1 > 0) }),
        "gauge.vpn": .fixed { lock(isOpen: false) },
        "gauge.vpn.off": .fixed { lock(isOpen: true) },
        "gauge.disk": .filling(in: 18) { drive($0, under: driveLid) },
        "gauge.disk.volume": .filling(in: 18) { drive($0, under: ejectMark) },
        "gauge.battery.full": .filling(in: 22) { battery($0) },
        "gauge.battery.charging": .filling(in: 22) { battery($0, mark: bolt) },
        "gauge.battery.plugged": .filling(in: 22) { battery($0, mark: plug) },
        "gauge.clock": .fixed(clock),
        "gauge.memory.pages": .fixed { traffic(over: smallMemoryModule, width: 19) },
        "gauge.disk.activity": .fixed { traffic(over: driveBase, width: 18) },
        "gauge.country": .fixed(flag),
        "gauge.bluetooth": .fixed(headphones),
        "gauge.combined": .fixed(blocks),
        "gauge.general": .fixed(gear),
        "gauge.about": .fixed(info),
    ]

    // MARK: - Icons

    /// A chip with three pins a side; its die fills from the bottom.
    private static func chip(_ step: Int) -> GaugeIcon {
        var pins: [Path] = []
        for offset: CGFloat in [3, 6, 9] {
            pins.append(box(offset, 0, offset + 1, 13, radius: 0.4))
            pins.append(box(0, offset, 13, offset + 1, radius: 0.4))
        }
        let package = joined(pins + [box(1, 1, 12, 12, radius: 2.6)]).subtracting(box(3, 3, 10, 10, radius: 1.4))
        let die = split(box(4, 4, 9, 9, radius: 0.7), at: step, of: 5, by: box(4, 9 - CGFloat(step), 9, 9))
        return GaugeIcon(width: 13, solid: joined([package, die.solid]), faded: die.faded)
    }

    /// A card with its bracket on the left; its fan is a pie of the load.
    private static func graphicsCard(_ step: Int) -> GaugeIcon {
        let card = joined([
            box(0, 1, 19, 10, radius: 2.2), box(0, 1, 2, 12, radius: 0.8), box(5, 9, 13, 12, radius: 0.8),
        ])
        let vents = [3, 5, 7].map { box(4, $0, 7, $0 + 1, radius: 0.4) }
        let middle = CGPoint(x: 13.5, y: 5.5)
        let fan = split(
            circle(middle, radius: 2.5), at: step, of: 24,
            by: pie(middle, radius: 4, from: -90, degrees: Double(step) * 15))
        return GaugeIcon(
            width: 19,
            solid: joined([card.subtracting(joined(vents + [circle(middle, radius: 3.5)])), fan.solid]),
            faded: fan.faded)
    }

    /// A speedometer whose scale fills up to its needle.
    private static func dial(_ step: Int) -> GaugeIcon {
        let middle = CGPoint(x: 9, y: 10)
        let degrees = Double(step) * 9
        let scale = split(
            pie(middle, radius: 9, from: 180, degrees: 180).subtracting(circle(middle, radius: 5.5)),
            at: step, of: 20,
            // From before the scale's end, so that no edge of the one lies on an edge of the other.
            by: pie(middle, radius: 11, from: 170, degrees: 10 + degrees))
        let needle = box(4.5, 9.3, 9, 10.7, radius: 0.7).applying(turn(degrees, around: middle))
        return GaugeIcon(
            width: 18, solid: joined([scale.solid, needle, circle(middle, radius: 2)]), faded: scale.faded)
    }

    /// A memory module with four chips, filled from the left.
    private static func memoryModule(_ step: Int) -> GaugeIcon {
        let contacts = stride(from: 1, through: 16, by: 3).map { box($0, 8, $0 + 2, 12, radius: 0.6) }
        let chips = [3, 6, 11, 14].map { box($0, 3, $0 + 2, 7, radius: 0.5) }
        let module = joined(contacts + [box(0, 1, 19, 10, radius: 2.2)]).subtracting(joined(chips))
        let parts = split(module, at: step, of: 19, by: box(0, 0, CGFloat(step), height))
        return GaugeIcon(width: 19, solid: parts.solid, faded: parts.faded)
    }

    /// A thermometer with three marks. The column rises, and the marks it has reached are solid.
    private static func thermometer(_ step: Int) -> GaugeIcon {
        let top = 7 - CGFloat(step)
        let middle = CGPoint(x: 3.5, y: 9.5)
        let bulb = circle(middle, radius: 3.5)
        let tube = split(
            box(1, 0, 6, 10, radius: 2.5).subtracting(bulb), at: step, of: 7, by: box(0, top, 11, 13))
        let column = joined([box(2.9, max(top + 1.3, 3), 4.1, 10, radius: 0.6), circle(middle, radius: 1.5)])
        let marks = [1, 3, 5].map { box(8, $0, 11, $0 + 1, radius: 0.4) }
        let reached = marks.filter { $0.boundingRect.maxY > top }
        return GaugeIcon(
            width: 11,
            solid: joined([joined([tube.solid, bulb]).subtracting(column)] + reached),
            faded: joined([tube.faded] + marks.filter { !reached.contains($0) }))
    }

    /// A fan with three blades.
    private static func fan() -> GaugeIcon {
        let middle = CGPoint(x: 6.6, y: 7.1)
        let blade = Path { path in
            path.move(to: CGPoint(x: -0.7, y: -0.8))
            path.addCurve(
                to: CGPoint(x: 1.3, y: -6.7), control1: CGPoint(x: -4, y: -3), control2: CGPoint(x: -3, y: -7))
            path.addCurve(
                to: CGPoint(x: 1.3, y: -0.8), control1: CGPoint(x: 5.5, y: -6.2), control2: CGPoint(x: 4.2, y: -2.5))
            path.closeSubpath()
        }
        let blades = [105, 225, 345].map { degrees in
            blade.applying(CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: degrees * .pi / 180))
        }
        return GaugeIcon(
            width: 13,
            solid: joined(blades).subtracting(circle(middle, radius: 2.3)).union(circle(middle, radius: 1.4)))
    }

    /// Download beside upload; a direction at rest is faded.
    private static func arrows(down: Bool, upward: Bool) -> GaugeIcon {
        func arrow(_ middle: CGFloat, from start: CGFloat, to end: CGFloat) -> Path {
            let barb: CGFloat = start < end ? -3 : 3
            return Path { path in
                path.move(to: CGPoint(x: middle, y: start))
                path.addLine(to: CGPoint(x: middle, y: end))
                path.move(to: CGPoint(x: middle - 3, y: end + barb))
                path.addLine(to: CGPoint(x: middle, y: end))
                path.addLine(to: CGPoint(x: middle + 3, y: end + barb))
            }
            .strokedPath(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        let both = [(arrow(4, from: 2, to: 11), down), (arrow(11, from: 11, to: 2), upward)]
        return GaugeIcon(
            width: 15, solid: joined(both.filter(\.1).map(\.0)), faded: joined(both.filter { !$0.1 }.map(\.0)))
    }

    /// A padlock; open, its shackle is up and free on the right.
    private static func lock(isOpen: Bool) -> GaugeIcon {
        let top: CGFloat = isOpen ? 3.5 : 4
        let shackle = Path { path in
            path.move(to: CGPoint(x: 2.5, y: 7))
            path.addLine(to: CGPoint(x: 2.5, y: top))
            path.addArc(
                center: CGPoint(x: 5, y: top), radius: 2.5, startAngle: .degrees(180), endAngle: .degrees(360),
                clockwise: false)
            if !isOpen { path.addLine(to: CGPoint(x: 7.5, y: 7)) }
        }
        .strokedPath(StrokeStyle(lineWidth: isOpen ? 1.6 : 1.8, lineCap: isOpen ? .round : .butt))
        let keyhole = joined([circle(CGPoint(x: 5, y: 8.8), radius: 1.1), box(4.5, 8.8, 5.5, 11, radius: 0.5)])
        return GaugeIcon(
            width: 10, solid: shackle.union(box(0, 6, 10, 12.5, radius: 1.9)).subtracting(keyhole))
    }

    /// A drive, filled from the left, with `top` over it.
    private static func drive(_ step: Int, under top: Path) -> GaugeIcon {
        let base = split(driveBase, at: step, of: 18, by: box(0, 0, CGFloat(step), height))
        return GaugeIcon(width: 18, solid: joined([top, base.solid]), faded: base.faded)
    }

    private static let driveBase = box(0, 6, 18, 12, radius: 2.1)
        .subtracting(circle(CGPoint(x: 14, y: 9), radius: 1))
    private static let driveLid = softened([(4.4, 1.6), (13.6, 1.6), (16, 4.4), (2, 4.4)], by: 1.2)
    private static let ejectMark = softened([(9, 1.6), (13, 4.4), (5, 4.4)], by: 1.2)

    /// A battery like macOS's, filled from the left, with `mark` cut free of it.
    private static func battery(_ step: Int, mark: Path? = nil) -> GaugeIcon {
        let isFull = step == 22
        let tip = Path { path in
            path.move(to: CGPoint(x: 23, y: 4.5))
            path.addCurve(
                to: CGPoint(x: 23, y: 8.5), control1: CGPoint(x: 25.5, y: 5.2), control2: CGPoint(x: 25.5, y: 7.8))
            path.closeSubpath()
        }
        var body = box(0, 1, 22, 12, radius: 3.5)
        if let mark { body = body.subtracting(widened(mark, by: 1.1)) }
        let parts = split(body, at: step, of: 22, by: box(0, 0, CGFloat(step), height))
        return GaugeIcon(
            width: 25,
            solid: joined([parts.solid] + [mark, isFull ? tip : nil].compactMap(\.self)),
            faded: joined([parts.faded] + (isFull ? [] : [tip])))
    }

    private static let bolt = softened(
        [(12.6, 0.4), (7.2, 7.2), (10.5, 7.2), (9.4, 12.6), (14.8, 5.8), (11.5, 5.8)], by: 0.6)

    private static let plug: Path = {
        let cup = Path { path in
            path.move(to: CGPoint(x: 7.5, y: 3.4))
            path.addLine(to: CGPoint(x: 14.5, y: 3.4))
            path.addLine(to: CGPoint(x: 14.5, y: 5.6))
            path.addCurve(
                to: CGPoint(x: 7.5, y: 5.6), control1: CGPoint(x: 14.5, y: 10.4), control2: CGPoint(x: 7.5, y: 10.4))
            path.closeSubpath()
        }
        return joined([
            cup, box(8.7, 0, 10.1, 5, radius: 0.7), box(11.9, 0, 13.3, 5, radius: 0.7),
            box(10.2, 7, 11.8, 13, radius: 0.7),
        ])
    }()

    /// A clock face with its hands cut out.
    private static func clock() -> GaugeIcon {
        let hands = Path { path in
            path.move(to: CGPoint(x: 6.5, y: 3))
            path.addLine(to: CGPoint(x: 6.5, y: 6.8))
            path.addLine(to: CGPoint(x: 9, y: 8.2))
        }
        .strokedPath(StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        return GaugeIcon(width: 13, solid: circle(CGPoint(x: 6.5, y: 6.5), radius: 6.5).subtracting(hands))
    }

    /// Data on its way down and up, over `base`.
    private static func traffic(over base: Path, width: CGFloat) -> GaugeIcon {
        let left = (width / 2 - 4.5).rounded()
        let right = width - left
        let down = softened([(left - 2.4, 1.5), (left + 2.4, 1.5), (left, 4.3)], by: 1)
        let upward = softened([(right - 2.4, 4.3), (right + 2.4, 4.3), (right, 1.5)], by: 1)
        return GaugeIcon(width: width, solid: joined([base, down, upward]))
    }

    private static let smallMemoryModule = joined(
        stride(from: 1, through: 16, by: 3).map { box($0, 8, $0 + 2, 12, radius: 0.6) }
            + [box(0, 6, 19, 10.5, radius: 1.6)])

    /// A flag that waves.
    private static func flag() -> GaugeIcon {
        let cloth = Path { path in
            path.move(to: CGPoint(x: 1, y: 1.3))
            path.addCurve(
                to: CGPoint(x: 6.5, y: 1.5), control1: CGPoint(x: 2.8, y: 0.1), control2: CGPoint(x: 4.6, y: 0.4))
            path.addCurve(
                to: CGPoint(x: 12, y: 1.3), control1: CGPoint(x: 8.4, y: 2.6), control2: CGPoint(x: 10.2, y: 2.4))
            path.addLine(to: CGPoint(x: 12, y: 7.8))
            path.addCurve(
                to: CGPoint(x: 6.5, y: 8), control1: CGPoint(x: 10.2, y: 8.9), control2: CGPoint(x: 8.4, y: 9.1))
            path.addCurve(
                to: CGPoint(x: 1, y: 7.8), control1: CGPoint(x: 4.6, y: 6.9), control2: CGPoint(x: 2.8, y: 6.6))
            path.closeSubpath()
        }
        return GaugeIcon(width: 12, solid: joined([box(0, 0, 1.8, 13, radius: 0.9), cloth]))
    }

    /// Headphones, for Bluetooth devices.
    private static func headphones() -> GaugeIcon {
        let band = Path { path in
            path.move(to: CGPoint(x: 1, y: 9))
            path.addLine(to: CGPoint(x: 1, y: 7))
            path.addArc(
                center: CGPoint(x: 7, y: 7), radius: 6, startAngle: .degrees(180), endAngle: .degrees(360),
                clockwise: false)
            path.addLine(to: CGPoint(x: 13, y: 9))
        }
        .strokedPath(StrokeStyle(lineWidth: 1.8))
        return GaugeIcon(
            width: 14, solid: joined([band, box(0, 7, 4.2, 13, radius: 1.7), box(9.8, 7, 14, 13, radius: 1.7)]))
    }

    /// Several items in one: four blocks.
    private static func blocks() -> GaugeIcon {
        GaugeIcon(
            width: 13,
            solid: joined([
                box(0, 0, 6, 7, radius: 1.3), box(7, 0, 13, 4, radius: 1.3), box(0, 8, 6, 13, radius: 1.3),
                box(7, 5, 13, 13, radius: 1.3),
            ]))
    }

    /// A gear with eight teeth.
    private static func gear() -> GaugeIcon {
        let middle = CGPoint(x: 6.5, y: 6.5)
        let teeth = [0, 45, 90, 135].map { box(5.2, 0, 7.8, 13, radius: 0.8).applying(turn($0, around: middle)) }
        return GaugeIcon(
            width: 13, solid: joined(teeth + [circle(middle, radius: 5)]).subtracting(circle(middle, radius: 2.1)))
    }

    /// The letter i in a disc.
    private static func info() -> GaugeIcon {
        let letter = joined([circle(CGPoint(x: 6.5, y: 3.7), radius: 1.1), box(5.6, 5.6, 7.4, 10.4, radius: 0.8)])
        return GaugeIcon(width: 13, solid: circle(CGPoint(x: 6.5, y: 6.5), radius: 6.5).subtracting(letter))
    }

    // MARK: - Shapes

    /// `shape` inside `level`, and the rest of it, at `step` of `count`.
    ///
    /// The first and the last step cut nothing: with nothing on one side, SwiftUI's operations
    /// give what is on the other (nothing minus a square is the square).
    private static func split(
        _ shape: Path, at step: Int, of count: Int, by level: Path
    ) -> (solid: Path, faded: Path) {
        if step <= 0 { return (Path(), shape) }
        if step >= count { return (shape, Path()) }
        return (shape.intersection(level), shape.subtracting(level))
    }

    private static func box(
        _ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat, radius: CGFloat = 0
    ) -> Path {
        Path(
            roundedRect: CGRect(x: left, y: top, width: right - left, height: bottom - top), cornerRadius: radius,
            style: .circular)
    }

    private static func circle(_ middle: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// A slice that begins at `start` degrees (0 is to the right) and goes clockwise.
    private static func pie(_ middle: CGPoint, radius: CGFloat, from start: Double, degrees: Double) -> Path {
        guard degrees > 0 else { return Path() }
        guard degrees < 360 else { return circle(middle, radius: radius) }
        return Path { path in
            path.move(to: middle)
            path.addArc(
                center: middle, radius: radius, startAngle: .degrees(start), endAngle: .degrees(start + degrees),
                clockwise: false)
            path.closeSubpath()
        }
    }

    private static func turn(_ degrees: Double, around middle: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: middle.x, y: middle.y)
            .rotated(by: degrees * .pi / 180)
            .translatedBy(x: -middle.x, y: -middle.y)
    }

    /// The polygon through `corners`, `width` / 2 points larger all around, with round corners.
    private static func softened(_ corners: [(CGFloat, CGFloat)], by width: CGFloat) -> Path {
        let polygon = Path { path in
            path.addLines(corners.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
        return widened(polygon, by: width / 2)
    }

    private static func widened(_ shape: Path, by distance: CGFloat) -> Path {
        shape.union(
            shape.strokedPath(StrokeStyle(lineWidth: 2 * distance, lineCap: .round, lineJoin: .round)))
    }

    private static func joined(_ shapes: [Path]) -> Path {
        shapes.filter { !$0.isEmpty }.reduce(Path()) { $0.isEmpty ? $1 : $0.union($1) }
    }
}
