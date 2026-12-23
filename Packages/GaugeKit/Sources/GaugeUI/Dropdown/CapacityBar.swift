import GaugeCore
import SwiftUI

/// A thin horizontal bar showing how full something is, such as a volume or a fan's
/// speed within its range: a capsule track with a capsule fill in `color`.
///
/// It is drawn by hand rather than with a linear `ProgressView`, because AppKit draws that
/// control in the system accent or grey inside a status-item popover and ignores `.tint`.
/// A `nil` fraction draws an empty, dimmed track.
public struct CapacityBar: View {
    /// The bar's height, in points.
    static let height: CGFloat = 6

    private let fraction: Double?
    private let color: Color

    /// Creates a bar filled to `fraction` (clamped to 0...1) in `color`; use a ``GaugeColor``
    /// member. `nil` means no value and draws an empty, dimmed track.
    public init(fraction: Double?, color: Color) {
        self.fraction = fraction
        self.color = color
    }

    /// The bar.
    public var body: some View {
        let fill = Self.fillFraction(fraction)
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: geometry.size.width * fill)
            }
        }
        .frame(height: Self.height)
        .dimmedWhenUnavailable(fraction == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(verbatim: Self.accessibilityText(fraction)))
    }

    /// The share of the track to fill: `fraction` clamped to 0...1; 0 for `nil` or non-finite input.
    nonisolated static func fillFraction(_ fraction: Double?) -> Double {
        guard let fraction, fraction.isFinite else { return 0 }
        return min(max(fraction, 0), 1)
    }

    /// What VoiceOver reads as the value: a whole percent, or "No data" for `nil`.
    static func accessibilityText(_ fraction: Double?, locale: Locale = .autoupdatingCurrent) -> String {
        guard let fraction else { return String(localized: "No data", bundle: .module, locale: locale) }
        return Formatters.percent(fillFraction(fraction), locale: locale)
    }
}
