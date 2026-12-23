import GaugeCore
import SwiftUI

/// The styles drawn as two small lines of text: Label & Value, a pair's arrows and rates, and
/// Stack.
extension MenuBarLabel {
    /// The item's caption over its value.
    var labelValueLines: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.caption).font(.system(size: Self.labelFontSize(appearance.textSize), weight: .medium))
            steadyValueText.font(smallValueFont)
        }
    }

    /// The pair's two values, each after its arrow: the arrow at the leading edge, the rate
    /// right-aligned, so the two lines' units line up and stay put.
    func arrowLines(_ pair: MenuBarPair) -> some View {
        lines(of: pair) { half in
            HStack(alignment: .firstTextBaseline, spacing: Self.pairSymbolSpacing) {
                Self.pairSymbol(half.symbol)
                columnText(half, of: pair, alignment: .trailing)
                    .font(Self.pairFont)
            }
        }
    }

    /// The pair's two values without their arrows, both starting at the leading edge, such as a
    /// city over its time.
    func stackLines(_ pair: MenuBarPair) -> some View {
        lines(of: pair) { half in
            columnText(half, of: pair, alignment: .leading)
                .font(smallValueFont)
        }
    }

    private func lines(
        of pair: MenuBarPair, @ViewBuilder line: (MenuBarPair.Half) -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            line(pair.top)
            line(pair.bottom)
        }
    }

    /// One half's value in a column as wide as the pair's reserved texts and both values.
    private func columnText(
        _ half: MenuBarPair.Half, of pair: MenuBarPair, alignment: Alignment
    ) -> some View {
        let sizingTexts = pair.reservedValueTexts + [pair.top, pair.bottom].map { $0.valueText ?? Self.placeholder }
        return ZStack(alignment: alignment) {
            ForEach(Array(sizingTexts.enumerated()), id: \.offset) { _, text in
                Text(verbatim: text).hidden()
            }
            valueText(half.valueText)
        }
    }

    // MARK: - Typography

    /// The font of the values the user can size and weigh: semibold unless they chose a weight.
    private var smallValueFont: Font {
        .system(
            size: Self.labelFontSize(appearance.textSize),
            weight: Self.fontWeight(appearance.textWeight ?? .semibold)
        )
        .monospacedDigit()
    }

    /// The text size of Label & Value and Stack: 9 pt, or 8 pt when small.
    static func labelFontSize(_ size: MenuBarTextSize) -> CGFloat {
        size == .small ? smallFontSize - 1 : smallFontSize
    }

    /// The font of a pair's rates.
    static var pairFont: Font { .system(size: smallFontSize, weight: .semibold).monospacedDigit() }

    /// A pair-line arrow, in the same small font as its rate.
    static func pairSymbol(_ name: String) -> some View {
        Image(systemName: name).font(pairFont).imageScale(.medium)
    }

    private static let smallFontSize: CGFloat = 9
    /// Layout space between a pair line's arrow and its rate.
    static let pairSymbolSpacing: CGFloat = 1
}
