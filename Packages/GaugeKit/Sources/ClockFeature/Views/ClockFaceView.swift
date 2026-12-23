import GaugeUI
import SwiftUI

/// A clock face, white by day and dark by night in both appearances. The large one has numerals
/// and may have a second hand; small ones have ticks.
///
/// It is drawn because macOS's own clock face, `NSDatePicker` in its `clockAndCalendar` style,
/// can't take this look.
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

    var body: some View {
        Canvas { context, size in
            let radius = size.width / 2
            let circle = Path(ellipseIn: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5))
            context.fill(circle, with: .color(paper))
            context.stroke(circle, with: .color(.primary.opacity(0.18)), lineWidth: 1)
            if showsNumerals {
                drawNumerals(context, radius)
            } else {
                drawTicks(context, radius)
            }
            drawHands(context, radius)
        }
        .frame(width: diameter, height: diameter)
    }

    /// The point `length` from the centre at `turn` of a full circle clockwise from the top.
    private func point(_ turn: Double, _ length: Double, _ radius: CGFloat) -> CGPoint {
        let angle = turn * 2 * .pi
        return CGPoint(x: radius + length * sin(angle), y: radius - length * cos(angle))
    }

    /// Draws a hand or tick at `turn`, from `reach.lowerBound` to `reach.upperBound` from the centre.
    private func line(
        _ context: GraphicsContext, turn: Double, reach: ClosedRange<Double>, style: (color: Color, width: CGFloat)
    ) {
        let radius = diameter / 2
        var path = Path()
        path.move(to: point(turn, reach.lowerBound, radius))
        path.addLine(to: point(turn, reach.upperBound, radius))
        context.stroke(path, with: .color(style.color), style: StrokeStyle(lineWidth: style.width, lineCap: .round))
    }

    private func drawNumerals(_ context: GraphicsContext, _ radius: CGFloat) {
        for number in 1...12 {
            let text = Text(verbatim: Self.numeral(number, locale: locale))
                .font(.system(size: diameter * 0.115, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
            context.draw(text, at: point(Double(number) / 12, radius * 0.78, radius))
        }
    }

    private func drawTicks(_ context: GraphicsContext, _ radius: CGFloat) {
        for index in 0..<12 {
            let isQuarter = index.isMultiple(of: 3)
            line(
                context, turn: Double(index) / 12, reach: radius * (isQuarter ? 0.78 : 0.84)...radius * 0.9,
                style: (ink.opacity(isQuarter ? 0.8 : 0.35), isQuarter ? 1.4 : 1))
        }
    }

    private func drawHands(_ context: GraphicsContext, _ radius: CGFloat) {
        let hourTurn = (Double(hour % 12) + Double(minute) / 60) / 12
        line(context, turn: hourTurn, reach: 0...radius * 0.48, style: (ink, diameter * 0.046))
        line(context, turn: Double(minute) / 60, reach: 0...radius * 0.7, style: (ink, diameter * 0.036))
        let tint = second == nil ? ink : GaugeColor.secondHand
        if let second {
            line(
                context, turn: Double(second) / 60, reach: -radius * 0.16...radius * 0.78,
                style: (tint, max(diameter * 0.014, 1)))
        }
        let dot = diameter * 0.035
        context.fill(
            Path(ellipseIn: CGRect(x: radius - dot, y: radius - dot, width: dot * 2, height: dot * 2)),
            with: .color(tint))
    }
}
