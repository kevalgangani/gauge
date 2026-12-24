import SwiftUI

/// What the drawings are made of.
extension GaugeIcon {
    /// `shape`, stretched by the little it takes to touch all four sides of `rect`.
    static func filling(_ rect: CGRect, with shape: Path) -> Path {
        let bounds = shape.cgPath.boundingBoxOfPath
        return shape.applying(
            CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .scaledBy(x: rect.width / bounds.width, y: rect.height / bounds.height)
                .translatedBy(x: -bounds.midX, y: -bounds.midY))
    }

    /// `shape` inside `level`, and the rest of it, at `step` of `count`.
    ///
    /// The first and the last step cut nothing: with nothing on one side, SwiftUI's operations
    /// give what is on the other (nothing minus a square is the square).
    static func split(
        _ shape: Path, at step: Int, of count: Int, by level: Path
    ) -> (solid: Path, faded: Path) {
        if step <= 0 { return (Path(), shape) }
        if step >= count { return (shape, Path()) }
        return (shape.intersection(level), shape.subtracting(level))
    }

    static func box(
        _ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat, radius: CGFloat = 0
    ) -> Path {
        Path(
            roundedRect: CGRect(x: left, y: top, width: right - left, height: bottom - top), cornerRadius: radius,
            style: .circular)
    }

    static func circle(_ middle: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// A slice that begins at `start` degrees (0 is to the right) and goes clockwise.
    static func pie(_ middle: CGPoint, radius: CGFloat, from start: Double, degrees: Double) -> Path {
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

    static func turn(_ degrees: Double, around middle: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: middle.x, y: middle.y)
            .rotated(by: degrees * .pi / 180)
            .translatedBy(x: -middle.x, y: -middle.y)
    }

    /// The polygon through `corners`, `width` / 2 points larger all around, with round corners.
    static func softened(_ corners: [(CGFloat, CGFloat)], by width: CGFloat) -> Path {
        let polygon = Path { path in
            path.addLines(corners.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
        return widened(polygon, by: width / 2)
    }

    static func widened(_ shape: Path, by distance: CGFloat) -> Path {
        shape.union(
            shape.strokedPath(StrokeStyle(lineWidth: 2 * distance, lineCap: .round, lineJoin: .round)))
    }

    static func joined(_ shapes: [Path]) -> Path {
        shapes.filter { !$0.isEmpty }.reduce(Path()) { $0.isEmpty ? $1 : $0.union($1) }
    }
}
