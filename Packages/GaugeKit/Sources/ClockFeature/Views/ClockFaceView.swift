import GaugeUI
import SwiftUI

/// A clock face, white by day and dark by night in both appearances. The large one has numerals
/// and may have a second hand; small ones have ticks.
///
/// It is drawn because macOS's own clock face, `NSDatePicker` in its `clockAndCalendar` style,
/// can't take this look. It is made of shapes and texts: a `Canvas` is drawn on the GPU, which takes 200 MB
/// for a while.
struct ClockFaceView: View {
    let hour: Int
    let minute: Int
    /// The second hand's position; `nil` for none.
    var second: Int?
    let isDay: Bool
    let diameter: CGFloat
    var showsNumerals = false
    var locale: Locale = .autoupdatingCurrent

    private var ink: Color { isDay ? .black : .white }
    private var paper: Color { isDay ? .white : Color(white: 0.11) }

    /// An hour mark's number, in the locale's digits.
    static func numeral(_ number: Int, locale: Locale) -> String { number.formatted(.number.locale(locale)) }

    private var radius: CGFloat { diameter / 2 }

    var body: some View {
        let circle = Path(ellipseIn: CGRect(x: 0, y: 0, width: diameter, height: diameter).insetBy(dx: 0.5, dy: 0.5))
        ZStack {
            circle.fill(paper)
            circle.stroke(.primary.opacity(0.18), lineWidth: 1)
            if showsNumerals { numerals } else { ticks }
            hands
        }
        .frame(width: diameter, height: diameter)
        // A clock runs the same way everywhere.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The point `length` from the centre at `turn` of a full circle clockwise from the top.
    private func point(_ turn: Double, _ length: Double) -> CGPoint {
        let angle = turn * 2 * .pi
        return CGPoint(x: radius + length * sin(angle), y: radius - length * cos(angle))
    }

    /// A hand or tick at `turn`, from `reach.lowerBound` to `reach.upperBound` from the centre.
    private func line(turn: Double, reach: ClosedRange<Double>, color: Color, width: CGFloat) -> some View {
        Path { path in
            path.move(to: point(turn, reach.lowerBound))
            path.addLine(to: point(turn, reach.upperBound))
        }
        .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    private var numerals: some View {
        ForEach(1...12, id: \.self) { number in
            Text(verbatim: Self.numeral(number, locale: locale))
                .font(.system(size: diameter * 0.115, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
                .fixedSize()
                .position(point(Double(number) / 12, radius * 0.78))
        }
    }

    private var ticks: some View {
        ForEach(0..<12, id: \.self) { index in
            let isQuarter = index.isMultiple(of: 3)
            line(
                turn: Double(index) / 12, reach: radius * (isQuarter ? 0.78 : 0.84)...radius * 0.9,
                color: ink.opacity(isQuarter ? 0.8 : 0.35), width: isQuarter ? 1.4 : 1)
        }
    }

    @ViewBuilder private var hands: some View {
        let hourTurn = (Double(hour % 12) + Double(minute) / 60) / 12
        line(turn: hourTurn, reach: 0...radius * 0.48, color: ink, width: diameter * 0.046)
        line(turn: Double(minute) / 60, reach: 0...radius * 0.7, color: ink, width: diameter * 0.036)
        let tint = second == nil ? ink : GaugeColor.secondHand
        if let second {
            line(
                turn: Double(second) / 60, reach: -radius * 0.16...radius * 0.78, color: tint,
                width: max(diameter * 0.014, 1))
        }
        let dot = diameter * 0.035
        Path(ellipseIn: CGRect(x: radius - dot, y: radius - dot, width: dot * 2, height: dot * 2)).fill(tint)
    }
}
