import SwiftUI

/// The signs that have a drawing of their own.
extension GaugeIcon {
    /// The icons that look different as a sign: the battery of the menu bar is too wide for a tile, and
    /// these SF Symbols don't stand in the middle of theirs. The menu bar draws them as macOS does.
    static let signs: [String: @Sendable () -> GaugeIcon] = [
        "gauge.battery.full": smallBattery,
        "gauge.battery.charging": smallBattery,
        "gauge.battery.plugged": smallBattery,
        "clock": clock,
        "headphones": headphones,
        "speaker.wave.2": speaker,
        "mic": microphone,
        "cup.and.saucer": cup,
        "rectangle.on.rectangle": windows,
        "arrow.left.and.right": widthArrow,
    ]

    /// A full battery that fits a tile.
    private static func smallBattery() -> GaugeIcon {
        GaugeIcon(width: 17, solid: joined([box(0, 2, 15, 11, radius: 2.8), box(16, 5, 17, 8, radius: 0.5)]))
    }

    /// A speaker with two waves.
    private static func speaker() -> GaugeIcon {
        let cone = softened([(3.5, 4.5), (6.4, 1.5), (7.5, 1.5), (7.5, 11.5), (6.4, 11.5), (3.5, 8.5)], by: 1)
        let waves = [4.4, 8].map { radius in
            Path { path in
                path.addArc(
                    center: CGPoint(x: 8, y: 6.5), radius: radius, startAngle: .degrees(-33), endAngle: .degrees(33),
                    clockwise: false)
            }
            .strokedPath(StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        return GaugeIcon(width: 17, solid: joined([box(0, 4, 5, 9, radius: 1), cone] + waves))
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

    /// A cup on its saucer.
    private static func cup() -> GaugeIcon {
        let bowl = Path { path in
            path.move(to: CGPoint(x: 1, y: 1))
            path.addLine(to: CGPoint(x: 12, y: 1))
            path.addLine(to: CGPoint(x: 12, y: 5))
            path.addCurve(to: CGPoint(x: 8, y: 9), control1: CGPoint(x: 12, y: 7.4), control2: CGPoint(x: 10.4, y: 9))
            path.addLine(to: CGPoint(x: 5, y: 9))
            path.addCurve(to: CGPoint(x: 1, y: 5), control1: CGPoint(x: 2.6, y: 9), control2: CGPoint(x: 1, y: 7.4))
            path.closeSubpath()
        }
        let handle = circle(CGPoint(x: 12, y: 4.5), radius: 3).subtracting(circle(CGPoint(x: 12, y: 4.5), radius: 1.5))
        return GaugeIcon(width: 15, solid: joined([bowl, handle, box(0, 10, 13, 12, radius: 1)]))
    }

    /// Two windows, one before the other.
    private static func windows() -> GaugeIcon {
        let front = box(4, 4, 15, 13, radius: 2.2)
        return GaugeIcon(
            width: 15, solid: joined([box(0, 0, 11, 9, radius: 2.2).subtracting(widened(front, by: 1)), front]))
    }

    /// An arrow to both sides, for a gap.
    private static func widthArrow() -> GaugeIcon {
        let left = softened([(0.5, 6.5), (4.5, 2.5), (4.5, 10.5)], by: 1)
        let right = softened([(14.5, 6.5), (10.5, 2.5), (10.5, 10.5)], by: 1)
        return GaugeIcon(width: 15, solid: joined([left, right, box(4, 5, 11, 8)]))
    }
}
