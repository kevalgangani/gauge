import SwiftUI

/// The signs that have a drawing of their own.
extension GaugeIcon {
    /// The icons that look different as a sign. In the menu bar an icon may be wide, because it shows a value;
    /// a sign is 13 points wide at most, so that all have the same room around them on a tile. These SF
    /// Symbols are drawn for Gauge too, because macOS's don't stand in the middle of theirs. The menu bar has
    /// macOS's own.
    static let signs: [String: @Sendable () -> GaugeIcon] = [
        "gauge.gpu": graphicsCardSign,
        "gauge.load": dialSign,
        "gauge.memory": { GaugeIcon(width: 13, solid: memorySign) },
        "gauge.memory.pages": { traffic(above: smallMemorySign) },
        "gauge.network": arrowsSign,
        "gauge.disk": { drive(below: softened([(3.1, 1.6), (9.9, 1.6), (11.4, 4.4), (1.6, 4.4)], by: 1.2)) },
        "gauge.disk.volume": { drive(below: softened([(6.5, 1.6), (9.9, 4.4), (3.1, 4.4)], by: 1.2)) },
        "gauge.disk.activity": { traffic(above: driveSign) },
        "gauge.battery.full": batterySign,
        "gauge.battery.charging": batterySign,
        "gauge.battery.plugged": batterySign,
        "clock": clock,
        "headphones": headphones,
        "speaker.wave.2": speaker,
        "mic": microphone,
        "cup.and.saucer": cup,
        "rectangle.on.rectangle": windows,
        "arrow.left.and.right": widthArrow,
        "text.viewfinder": textInFrame,
    ]

    /// A graphics card with its bracket on the left, two vents and a fan.
    private static func graphicsCardSign() -> GaugeIcon {
        let card = joined([
            box(0, 2, 13, 10, radius: 1.8), box(0, 1, 2, 12, radius: 0.8), box(4, 9, 10, 12, radius: 0.8),
        ])
        let vents = [4, 7].map { box(3, $0, 5, $0 + 1, radius: 0.4) }
        let fan = CGPoint(x: 9, y: 6)
        return GaugeIcon(
            width: 13,
            solid: joined([card.subtracting(joined(vents + [circle(fan, radius: 3)])), circle(fan, radius: 1.8)]))
    }

    /// A speedometer with its needle on the right.
    private static func dialSign() -> GaugeIcon {
        let middle = CGPoint(x: 6.5, y: 9)
        let scale = pie(middle, radius: 6.5, from: 180, degrees: 180).subtracting(circle(middle, radius: 4.3))
        let needle = box(2.9, 8.4, 6.5, 9.6, radius: 0.6).applying(turn(130, around: middle))
        return GaugeIcon(width: 13, solid: joined([scale, needle, circle(middle, radius: 1.5)]))
    }

    /// A memory module with three chips.
    private static let memorySign = joined([box(0, 2, 13, 9, radius: 1.8), contactsSign(to: 11)])
        .subtracting(joined([2, 6, 10].map { box($0, 4, $0 + 1, 7, radius: 0.3) }))
    private static let smallMemorySign = joined([box(0, 6, 13, 10, radius: 1.4), contactsSign(to: 12)])
    private static func contactsSign(to bottom: CGFloat) -> Path {
        joined([1, 4, 7, 10].map { box($0, bottom - 3, $0 + 2, bottom, radius: 0.5) })
    }

    /// An arrow down beside one up.
    private static func arrowsSign() -> GaugeIcon {
        func arrow(_ middle: CGFloat, from start: CGFloat, to end: CGFloat) -> Path {
            let barb: CGFloat = start < end ? -2.6 : 2.6
            return Path { path in
                path.move(to: CGPoint(x: middle, y: start))
                path.addLine(to: CGPoint(x: middle, y: end))
                path.move(to: CGPoint(x: middle - 2.2, y: end + barb))
                path.addLine(to: CGPoint(x: middle, y: end))
                path.addLine(to: CGPoint(x: middle + 2.2, y: end + barb))
            }
            .strokedPath(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
        let both = joined([arrow(3.1, from: 2, to: 11), arrow(9.9, from: 11, to: 2)])
        return GaugeIcon(width: 13, solid: filling(CGRect(x: 0, y: 1, width: 13, height: 11), with: both))
    }

    /// A drive with `top` over it.
    private static func drive(below top: Path) -> GaugeIcon { GaugeIcon(width: 13, solid: joined([top, driveSign])) }
    private static let driveSign = box(0, 6, 13, 12, radius: 2).subtracting(circle(CGPoint(x: 10, y: 9), radius: 1))

    /// Data on its way down and up, above `base`.
    private static func traffic(above base: Path) -> GaugeIcon {
        let down = softened([(1.5, 1.5), (5.5, 1.5), (3.5, 4)], by: 1)
        let upward = softened([(7.5, 4), (11.5, 4), (9.5, 1.5)], by: 1)
        return GaugeIcon(width: 13, solid: joined([base, down, upward]))
    }

    /// A full battery.
    private static func batterySign() -> GaugeIcon {
        GaugeIcon(width: 13, solid: joined([box(0, 3, 11, 10, radius: 2.2), box(12, 5, 13, 8, radius: 0.5)]))
    }

    /// A speaker with two waves.
    private static func speaker() -> GaugeIcon {
        let cone = softened([(2, 4.5), (5, 1.5), (5.5, 1.5), (5.5, 11.5), (5, 11.5), (2, 8.5)], by: 1)
        let waves = [(3.2, 38.0), (6.2, 40.0)].map { radius, degrees in
            Path { path in
                path.addArc(
                    center: CGPoint(x: 6, y: 6.5), radius: radius, startAngle: .degrees(-degrees),
                    endAngle: .degrees(degrees), clockwise: false)
            }
            .strokedPath(StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
        return GaugeIcon(width: 13, solid: joined([box(0, 4, 4, 9, radius: 1), cone] + waves))
    }

    /// A microphone on its stand.
    private static func microphone() -> GaugeIcon {
        let holder = Path { path in
            path.move(to: CGPoint(x: 1, y: 5.5))
            path.addLine(to: CGPoint(x: 1, y: 6))
            path.addArc(
                center: CGPoint(x: 5.5, y: 6), radius: 4.5, startAngle: .degrees(180), endAngle: .degrees(0),
                clockwise: true)
            path.addLine(to: CGPoint(x: 10, y: 5.5))
        }
        .strokedPath(StrokeStyle(lineWidth: 2, lineCap: .round))
        return GaugeIcon(
            width: 11, solid: joined([box(3, 0, 8, 8, radius: 2.5), holder, box(4, 10.5, 7, 13, radius: 0.8)]))
    }

    /// A cup in the middle of its saucer.
    private static func cup() -> GaugeIcon {
        let bowl = Path { path in
            path.move(to: CGPoint(x: 1, y: 1.8))
            path.addQuadCurve(to: CGPoint(x: 1.8, y: 1), control: CGPoint(x: 1, y: 1))
            path.addLine(to: CGPoint(x: 9.2, y: 1))
            path.addQuadCurve(to: CGPoint(x: 10, y: 1.8), control: CGPoint(x: 10, y: 1))
            path.addLine(to: CGPoint(x: 10, y: 5))
            path.addCurve(to: CGPoint(x: 6, y: 9), control1: CGPoint(x: 10, y: 7.4), control2: CGPoint(x: 8.4, y: 9))
            path.addLine(to: CGPoint(x: 5, y: 9))
            path.addCurve(to: CGPoint(x: 1, y: 5), control1: CGPoint(x: 2.6, y: 9), control2: CGPoint(x: 1, y: 7.4))
            path.closeSubpath()
        }
        let handle = box(8, 2, 13, 7, radius: 2.5).subtracting(box(8, 3, 12, 6, radius: 1.5))
        return GaugeIcon(width: 13, solid: joined([bowl, handle, box(0, 10, 13, 12, radius: 1)]))
    }

    /// Two windows, one before the other.
    private static func windows() -> GaugeIcon {
        let front = box(4, 5, 13, 12, radius: 1.8)
        let back = box(0, 1, 10, 9, radius: 1.8)
        return GaugeIcon(width: 13, solid: joined([back.subtracting(widened(front, by: 1.5)), front]))
    }

    /// Lines of text between the corners of a frame.
    private static func textInFrame() -> GaugeIcon {
        let corner = Path { path in
            path.move(to: CGPoint(x: 0.75, y: 4))
            path.addLine(to: CGPoint(x: 0.75, y: 2.5))
            path.addQuadCurve(to: CGPoint(x: 2.5, y: 0.75), control: CGPoint(x: 0.75, y: 0.75))
            path.addLine(to: CGPoint(x: 4, y: 0.75))
        }
        .strokedPath(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        let middle = CGPoint(x: 6.5, y: 6.5)
        let corners = [0, 90, 180, 270].map { corner.applying(turn($0, around: middle)) }
        let lines = [box(3, 4, 10, 5, radius: 0.5), box(3, 6, 10, 7, radius: 0.5), box(3, 8, 8, 9, radius: 0.5)]
        return GaugeIcon(
            width: 13, solid: filling(CGRect(x: 0, y: 0, width: 13, height: 13), with: joined(corners + lines)))
    }

    /// An arrow to both sides, for a gap.
    private static func widthArrow() -> GaugeIcon {
        let left = softened([(0.5, 6.5), (3.5, 3), (3.5, 10)], by: 1)
        let right = softened([(12.5, 6.5), (9.5, 3), (9.5, 10)], by: 1)
        return GaugeIcon(width: 13, solid: joined([left, right, box(3, 5.5, 10, 7.5)]))
    }
}
