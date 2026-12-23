import SwiftUI

/// How the parts of a ``RingView`` share the circle.
enum RingLayout {
    /// One segment of the ring, from `start` to `end` in turns clockwise from the top.
    struct Segment: Equatable {
        var start: Double
        var end: Double
        /// How much of the segment is filled, 0...1.
        let fill: Double
        /// The segment's colour; nil for a rest in the neutral track colour.
        let color: Color?
        /// Whether it is what the parts leave, drawn dimmed.
        let isRest: Bool
    }

    /// The shortest segment that can still be seen between its two gaps.
    static let minimumShare = 0.028
    /// A smaller rest isn't drawn: the value in the middle already reads "100%".
    private static let smallestRest = 0.005

    /// The segments, in the order of `parts`, then the rest. Together they always fill the circle.
    ///
    /// Each part is as long as its share, cut to what the parts before it leave. Shares of 0 are
    /// left out; one too small to see is lengthened, and the rest gives up the room.
    static func segments(_ parts: [RingPart]) -> [Segment] {
        var left = 1.0
        var shares: [Double] = []
        var segments: [Segment] = []
        for part in parts {
            let share = min(CapacityBar.fillFraction(part.fraction), left)
            guard share > 0 else { continue }
            left -= share
            shares.append(share)
            segments.append(
                Segment(
                    start: 0, end: 0, fill: CapacityBar.fillFraction(part.fill), color: part.color, isRest: false))
        }
        let hasRest = shares.isEmpty || left >= smallestRest
        if hasRest {
            shares.append(left)
            segments.append(
                Segment(start: 0, end: 0, fill: 1, color: parts.count == 1 ? parts[0].color : nil, isRest: true))
        }
        var end = 0.0
        for (index, share) in readable(shares, lastIsRest: hasRest).enumerated() {
            segments[index].start = end
            end += share
            segments[index].end = end
        }
        // Whatever rounding, or a rest too small to draw, left over.
        segments[segments.count - 1].end = 1
        return segments
    }

    /// `shares` with the small ones raised to ``minimumShare``. The rest gives the room if it can,
    /// then the others, each by how much it has to spare.
    private static func readable(_ shares: [Double], lastIsRest: Bool) -> [Double] {
        let floor = min(minimumShare, 1 / Double(shares.count))
        var needed = shares.reduce(0) { $0 + max(floor - $1, 0) }
        guard shares.count > 1, needed > 0 else { return shares }
        var result = shares.map { max($0, floor) }
        if lastIsRest {
            let given = min(result[result.count - 1] - floor, needed)
            result[result.count - 1] -= given
            needed -= given
        }
        let spare = result.reduce(0) { $0 + $1 - floor }
        guard needed > 0, spare > 0 else { return result }
        return result.map { $0 - ($0 - floor) * needed / spare }
    }
}

/// The outline of one segment: a thick arc with rounded corners, between gaps as wide at the inner
/// edge as at the outer one. A whole turn is a closed ring without a gap.
///
/// `fill` keeps the inner edge and the gaps and takes thickness off the outside.
struct RingSegmentShape: Shape {
    /// The inner radius as a share of the outer one.
    static let innerRatio = 0.63
    /// The gap between two segments, as a share of the ring's diameter.
    static let gapRatio = 0.024
    /// The corners' radius, as a share of the ring's diameter.
    private static let cornerRatio = 0.045
    /// The thinnest fill that can be seen, in points.
    private static let minimumThickness = 2.6

    let start: Double
    let end: Double
    var fill = 1.0

    /// How thick a segment `full` points thick is drawn for `fill`; 0 for nothing.
    static func thickness(_ full: Double, fill: Double) -> Double {
        fill > 0 ? min(max(full * fill, minimumThickness), full) : 0
    }

    /// The radius of the corners: `wanted`, or less where the segment is too thin, or too short for
    /// two of them side by side.
    ///
    /// A corner's middle is `halfGap` plus its radius away from the segment's straight edge, so seen
    /// from the ring's middle, two take up `2 * asin((halfGap + corner) / radius)` of the sweep.
    static func corner(outer: Double, inner: Double, halfGap: Double, sweep: Double, wanted: Double) -> Double {
        let widest = min(wanted, (outer - inner) / 2)
        guard sweep < .pi else { return widest }
        let half = sin(sweep / 2)
        return max(min(widest, (half * inner - halfGap) / (1 - half), (half * outer - halfGap) / (1 + half)), 0)
    }

    func path(in rect: CGRect) -> Path {
        let diameter = Double(min(rect.width, rect.height))
        let inner = diameter / 2 * Self.innerRatio
        let thickness = Self.thickness(diameter / 2 - inner, fill: fill)
        guard thickness > 0, end > start else { return Path() }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard end - start < 1 else {
            return Self.closedRing(center: center, outer: inner + thickness, inner: inner)
        }
        return segment(center: center, outer: inner + thickness, inner: inner, diameter: diameter)
    }

    private static func closedRing(center: CGPoint, outer: Double, inner: Double) -> Path {
        var path = Path()
        // Opposite ways round, so the inner circle is a hole.
        for (radius, clockwise) in [(outer, false), (inner, true)] {
            path.move(to: CGPoint(x: center.x + radius, y: center.y))
            path.addArc(
                center: center, radius: radius, startAngle: .zero, endAngle: .radians(clockwise ? -2 * .pi : 2 * .pi),
                clockwise: clockwise)
            path.closeSubpath()
        }
        return path
    }

    private func segment(center: CGPoint, outer: Double, inner: Double, diameter: Double) -> Path {
        let first = start * 2 * .pi - .pi / 2
        let last = end * 2 * .pi - .pi / 2
        let halfGap = diameter * Self.gapRatio / 2
        let corner = Self.corner(
            outer: outer, inner: inner, halfGap: halfGap, sweep: last - first, wanted: diameter * Self.cornerRatio)
        // How far past the segment's edges the corners' middles are, seen from the ring's middle.
        let outerInset = asin(min((halfGap + corner) / (outer - corner), 1))
        let innerInset = asin(min((halfGap + corner) / (inner + corner), 1))
        var path = Path()
        func addCorner(at angle: Double, radius: Double, from first: Double, upTo last: Double) {
            path.addArc(
                center: CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)),
                radius: corner, startAngle: .radians(first), endAngle: .radians(last), clockwise: false)
        }
        // Clockwise from the start's outer corner; `addArc` draws the straight edges in between.
        addCorner(
            at: first + outerInset, radius: outer - corner, from: first - .pi / 2, upTo: first + outerInset)
        path.addArc(
            center: center, radius: outer, startAngle: .radians(first + outerInset),
            endAngle: .radians(last - outerInset), clockwise: false)
        addCorner(at: last - outerInset, radius: outer - corner, from: last - outerInset, upTo: last + .pi / 2)
        addCorner(
            at: last - innerInset, radius: inner + corner, from: last + .pi / 2, upTo: last - innerInset + .pi)
        path.addArc(
            center: center, radius: inner, startAngle: .radians(last - innerInset),
            endAngle: .radians(first + innerInset), clockwise: true)
        addCorner(
            at: first + innerInset, radius: inner + corner, from: first + innerInset + .pi, upTo: first + 1.5 * .pi)
        path.closeSubpath()
        return path
    }
}
