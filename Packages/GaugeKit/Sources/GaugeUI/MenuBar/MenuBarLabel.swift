import AppKit
import GaugeCore
import SwiftUI

/// Renders any ``MenuBarItem`` in any ``MenuBarStyle``: the one menu bar renderer
/// every feature uses.
///
/// Symbol and value are one line of type, like the system's own extras: both in the menu
/// bar font (``fontSize``, 13 pt), the symbol at medium scale on the value's baseline, the
/// value with monospaced digits. Meters are centred on the value's cap height. Gauge's own
/// icons are solid and fill up with the reading's `fraction` (``GaugeIcon``).
///
/// Everything draws in the menu bar's foreground colour; only the value and meters turn
/// system red when the item's ``WarningRule`` triggers. A label remembers nothing: what the rule
/// said before comes from ``WarningStates``. The value starts right after its
/// symbol or meter, and the label is exactly as wide as what it shows, like the system's
/// own extras: the gaps between items stay even and the item narrows or widens as the
/// digit count changes. Monospaced digits keep the width steady while the count doesn't.
/// With no live value the text reads "—" and the graph or meter is dimmed. While
/// monitoring is paused (`\.isMonitoringPaused`) the whole label keeps its last value,
/// dimmed.
///
/// A reading with an ``MenuBarReading/activity`` draws two stacked ``MeterDots`` alone, in
/// any style, and VoiceOver reads its value text.
///
/// A reading with a ``MenuBarReading/pair`` (network ↓/↑, disk read/write) draws two
/// 9 pt lines, "↓ 23 kB/s", in Symbol & Value and Label & Value, with no item symbol
/// or caption, the same lines without arrows in Stack, and two bars in the Bar style. The
/// other styles use the reading's own value, `fraction` and `history`.
public struct MenuBarLabel: View {
    let item: MenuBarItem
    let reading: MenuBarReading
    private let options: MenuBarOptions
    private let wasWarning: Bool
    @Environment(\.isMonitoringPaused) private var isPaused

    /// Creates a label showing `reading` for `item` as `options` describe. `wasWarning` says
    /// whether the item was past its limit before this reading, which keeps the label red
    /// until the value is clearly back inside.
    public init(item: MenuBarItem, reading: MenuBarReading, options: MenuBarOptions, wasWarning: Bool = false) {
        self.item = item
        self.reading = reading
        self.options = options
        self.wasWarning = wasWarning
    }

    /// The label's opacity: dimmed while monitoring is paused, unless the item doesn't monitor.
    static func opacity(of item: MenuBarItem, isPaused: Bool) -> Double {
        isPaused && item.dimsWhenPaused ? pausedOpacity : 1
    }

    /// Whether `style` shows the value text: always for Symbol & Value and Label & Value,
    /// otherwise only when the user turned `showValue` on.
    public nonisolated static func showsValueText(style: MenuBarStyle, showValue: Bool) -> Bool {
        style.showsOptionalValue ? showValue : true
    }

    /// What VoiceOver reads as the value: the value text, or "No data" when unavailable
    /// (the visible "—" would be read as "em dash"). A pair reads both halves, for example
    /// "Download 1.2 MB/s, Upload 80 kB/s". A ``MenuBarReading/spokenValue`` replaces the
    /// value text, and also a pair without symbols, which only arranges the Stack style. A live
    /// value is followed by the reading's ``MenuBarReading/spokenStatus``, for example "80%, charging".
    public static func accessibilityValueText(for reading: MenuBarReading) -> String {
        guard let pair = reading.pair, pair.hasSymbols || reading.spokenValue == nil else {
            let value = spokenValue(reading.valueText.map { reading.spokenValue ?? $0 })
            guard reading.valueText != nil, let status = reading.spokenStatus else { return value }
            return String(localized: "\(value), \(status)", bundle: .module)
        }
        let topLabel = String(localized: pair.top.label)
        let topValue = spokenValue(pair.top.valueText)
        let bottomLabel = String(localized: pair.bottom.label)
        let bottomValue = spokenValue(pair.bottom.valueText)
        return String(localized: "\(topLabel) \(topValue), \(bottomLabel) \(bottomValue)", bundle: .module)
    }

    private static func spokenValue(_ text: String?) -> String {
        text ?? String(localized: "No data", bundle: .module)
    }

    /// Whether the item's warning rule triggers for this reading and these options.
    var isWarning: Bool {
        item.warningRule?.isTriggered(
            value: reading.warningValue, threshold: options.warningThreshold,
            enabled: options.warningEnabled, wasTriggered: wasWarning) == true
    }

    private var style: MenuBarStyle { item.resolvedStyle(options.style) }
    var appearance: MenuBarAppearance { options.appearance }
    /// The instance's own colour, or nil for the menu bar's.
    private var customColor: Color? { appearance.color?.color }
    private var color: Color { menuBarColor(isWarning: isWarning, custom: customColor) }

    /// The label.
    public var body: some View {
        content
            .menuBarTextCentre(isEnabled: isOneLineOfText)
            .foregroundStyle(customColor.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            // Paused: the last value stays, dimmed like an unavailable one.
            .opacity(Self.opacity(of: item, isPaused: isPaused))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(item.title))
            .accessibilityValue(Text(verbatim: Self.accessibilityValueText(for: reading)))
    }

    /// Whether the label is one line of 13 pt text (with a symbol or meter), which sits where
    /// the system's menu bar text does; two-line and meter-only labels centre as a block.
    private var isOneLineOfText: Bool {
        guard reading.activity == nil else { return false }
        return switch style {
        case .value, .text, .stack: drawnPair == nil
        case .labelValue: false
        case .graph, .ring, .bar, .histogram: options.showValue
        }
    }

    /// The reading's pair when the style draws both halves, or nil when it draws the reading's
    /// own value.
    private var drawnPair: MenuBarPair? {
        switch style {
        case .bar, .stack: reading.pair
        case .value, .labelValue: reading.pair?.hasSymbols == true ? reading.pair : nil
        case .graph, .ring, .histogram, .text: nil
        }
    }

    @ViewBuilder private var content: some View {
        if let activity = reading.activity {
            MeterDots(activity: activity, isWarning: isWarning, tint: customColor)
                .dimmedWhenUnavailable(!reading.isAvailable)
        } else if let pair = drawnPair {
            pairContent(pair)
        } else {
            singleContent
        }
    }

    @ViewBuilder private var singleContent: some View {
        switch style {
        case .value:
            HStack(alignment: .firstTextBaseline, spacing: Self.spacing(after: symbolName)) {
                if reading.valueLayout != .textOnly {
                    symbol(size: appearance.textSize == .small ? Self.smallTextFontSize : 0)
                }
                if reading.valueLayout != .symbolOnly {
                    lineOfValueText
                }
            }
            .dimmedWhenUnavailable(reading.isDimmed)
        case .text, .stack:
            lineOfValueText
                .dimmedWhenUnavailable(reading.isDimmed)
        case .labelValue:
            labelValueLines
        case .histogram:
            meterContent(leadingSymbol: true) { graphic }
        case .graph, .ring, .bar:
            meterContent { graphic }
        }
    }

    /// A meter (or two) centred on the value's cap height, then the optional value. With
    /// `leadingSymbol`, the item's symbol comes first, set on the value's baseline exactly as
    /// in Symbol & Value.
    private func meterContent(leadingSymbol: Bool = false, @ViewBuilder _ meter: () -> some View) -> some View {
        let halfCapHeight = Self.capHeight / 2
        return HStack(alignment: .capCentre, spacing: Self.meterSpacing) {
            if leadingSymbol {
                symbol()
                    .alignmentGuide(.capCentre) { $0[.firstTextBaseline] - halfCapHeight }
                    .padding(
                        .trailing, Self.spacing(after: symbolName, otherwise: Self.meterSpacing) - Self.meterSpacing)
            }
            meter()
                .dimmedWhenUnavailable(!reading.isAvailable)
                .alignmentGuide(.capCentre) { $0[VerticalAlignment.center] }
            if Self.showsValueText(style: style, showValue: options.showValue) {
                steadyValueText
                    .font(Self.valueFont)
                    .alignmentGuide(.capCentre) { $0[.firstTextBaseline] - halfCapHeight }
            }
        }
    }

    /// Two lines in the text styles, or two bars (plus the optional value) in Bar.
    @ViewBuilder private func pairContent(_ pair: MenuBarPair) -> some View {
        switch style {
        case .bar:
            meterContent {
                HStack(spacing: Self.pairBarSpacing) {
                    MeterBar(fraction: pair.top.fraction ?? 0, isWarning: isWarning, tint: customColor)
                    MeterBar(fraction: pair.bottom.fraction ?? 0, isWarning: isWarning, tint: customColor)
                }
            }
        case .stack: stackLines(pair)
        default: arrowLines(pair)
        }
    }

    @ViewBuilder private var graphic: some View {
        switch style {
        case .ring:
            MeterRing(fraction: reading.fraction ?? 0, isWarning: isWarning, tint: customColor)
        case .bar:
            MeterBar(fraction: reading.fraction ?? 0, isWarning: isWarning, tint: customColor)
        case .histogram:
            HistoryBars(
                values: reading.history, range: reading.historyRange, isWarning: isWarning, tint: customColor,
                barCount: HistoryBars.barCount(for: appearance.graphWidth))
        default:
            Sparkline(values: reading.history, range: reading.historyRange)
                .tint(color)
                .frame(width: Self.sparklineWidth(appearance.graphWidth), height: 16)
        }
    }

    /// The value, or "—" without one, exactly as wide as its text.
    func valueText(_ text: String?) -> some View {
        Text(verbatim: text ?? Self.placeholder)
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }

    /// The reading's value at the start of a column as wide as the widest of it and the reading's
    /// reserved texts, so the item keeps its width as the value changes. The room left over is
    /// behind the text: its distance to the icon is the same for every value and every item.
    var steadyValueText: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(reading.reservedValueTexts.enumerated()), id: \.offset) { _, text in
                Text(verbatim: text).monospacedDigit().lineLimit(1).fixedSize().hidden()
            }
            valueText(reading.valueText)
        }
    }

    /// The reading's value as one line of menu bar text, in the chosen size and weight.
    private var lineOfValueText: some View {
        steadyValueText
            .font(Self.valueFont(size: appearance.textSize, weight: appearance.textWeight))
    }

    // MARK: - Typography

    /// The menu bar font's point size (13 pt by default), shared by symbols and values the
    /// way the system's own extras (Battery, Clock) set icon and text as one line of type.
    static var fontSize: CGFloat { NSFont.menuBarFont(ofSize: 0).pointSize }
    /// The menu bar font's cap height, which meters are centred on.
    static var capHeight: CGFloat { NSFont.menuBarFont(ofSize: 0).capHeight }
    /// The value font: the menu bar font with monospaced digits.
    static var valueFont: Font { Font(NSFont.menuBarFont(ofSize: 0) as CTFont).monospacedDigit() }

    /// The Symbol & Value font at `size`, in `weight` or the menu bar font's own; the
    /// regular size and no weight is ``valueFont``.
    static func valueFont(size: MenuBarTextSize, weight: MenuBarTextWeight?) -> Font {
        guard size != .regular || weight != nil else { return valueFont }
        let font = Font(NSFont.menuBarFont(ofSize: textFontSize(size)) as CTFont)
        return (weight.map { font.weight(fontWeight($0)) } ?? font).monospacedDigit()
    }

    /// The Symbol & Value text size: the menu bar font's, or 11 pt when small.
    static func textFontSize(_ size: MenuBarTextSize) -> CGFloat {
        size == .small ? smallTextFontSize : fontSize
    }

    static func fontWeight(_ weight: MenuBarTextWeight) -> Font.Weight {
        switch weight {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        }
    }

    /// The width of the Graph style's sparkline: 24, 34 or 50 pt.
    static func sparklineWidth(_ width: MenuBarGraphWidth) -> CGFloat {
        switch width {
        case .narrow: 24
        case .regular: 34
        case .wide: 50
        }
    }

    /// The name of the symbol the label shows: the reading's, or else the item's.
    private var symbolName: String { reading.symbolName ?? item.symbolName }

    /// The label's symbol, at the reading's level. Two rates are two levels.
    private func symbol(size: CGFloat = 0) -> some View {
        let rates = reading.pair.flatMap { $0.hasSymbols ? $0 : nil }
        return Self.symbol(
            symbolName, overlay: reading.symbolOverlay, size: size,
            level: rates.map(\.top.fraction) ?? reading.fraction, secondLevel: rates?.bottom.fraction)
    }

    /// An item symbol set in the menu bar font at medium scale. Placed on the value's
    /// first-text baseline, SF Symbols centre on the cap height like text.
    /// An `overlay` is drawn on the symbol and knocked out of it (see ``MenuBarSymbolOverlay``);
    /// it changes neither the symbol's size nor its baseline.
    ///
    /// One of Gauge's own icons is solid and shows `level` (see ``GaugeIcon``).
    @ViewBuilder
    static func symbol(
        _ name: String, overlay: MenuBarSymbolOverlay? = nil, size: CGFloat = 0, level: Double? = nil,
        secondLevel: Double? = nil
    ) -> some View {
        if let icon = GaugeIcon.named(name, level: level, secondLevel: secondLevel) {
            let scale = iconScale(fontSize: NSFont.menuBarFont(ofSize: size).pointSize)
            GaugeIconView(icon: icon, scale: scale)
                .alignmentGuide(.firstTextBaseline) { _ in GaugeIcon.baseline * scale }
        } else {
            systemSymbol(name, overlay: overlay, size: size)
        }
    }

    /// How large Gauge's icons are beside text of `fontSize` points: their bodies stay a whole
    /// number of points high, 11 beside 13-point text and 9 beside 11-point text.
    nonisolated static func iconScale(fontSize: CGFloat) -> CGFloat {
        (fontSize * 11 / 13).rounded() / 11
    }

    /// Layout space between the symbol `name` and what follows it. Gauge's own icons fill their
    /// width, so theirs is all of the visible gap.
    static func spacing(after name: String, otherwise: CGFloat = symbolSpacing) -> CGFloat {
        GaugeIcon.drawings[name] == nil ? otherwise : iconSpacing
    }

    @ViewBuilder
    private static func systemSymbol(_ name: String, overlay: MenuBarSymbolOverlay?, size: CGFloat) -> some View {
        let image = Image(systemName: name)
            .font(Font(NSFont.menuBarFont(ofSize: size) as CTFont))
            .imageScale(.medium)
        if let overlay {
            image.overlay { MenuBarSymbolOverlayView(overlay: overlay) }.compositingGroup()
        } else {
            image
        }
    }

    /// Layout space between a symbol and its value. The symbol's and the digit's own side
    /// bearings add about 2 pt, so the visible gap is about 4 pt.
    static let symbolSpacing: CGFloat = 2
    /// Layout space between one of Gauge's own icons and its value: the digit's side bearing
    /// makes it about 5 pt.
    static let iconSpacing: CGFloat = 4
    /// Layout space between a meter and its value; meters have no side bearing.
    static let meterSpacing: CGFloat = 3
    /// How far below the cap height's centre a one-line label's vertical centre sits, so a
    /// container that centres the label puts the text where the system's own menu bar text
    /// is: 1 pt above the bar's middle (measured against the clock).
    static let textDrop: CGFloat = 1
    private static let smallTextFontSize: CGFloat = 11
    private static let pairBarSpacing: CGFloat = 2
    /// Shown in place of a value there isn't.
    static let placeholder = "—"
    /// The opacity of a label while monitoring is paused, the same as an unavailable meter's.
    static let pausedOpacity = 0.4
}

extension View {
    /// Moves the vertical centre guide to just below the first line's cap-height centre (see
    /// ``MenuBarLabel/textDrop``), so centring the view places its text like menu bar text.
    fileprivate func menuBarTextCentre(isEnabled: Bool) -> some View {
        let offset = MenuBarLabel.capHeight / 2 - MenuBarLabel.textDrop
        return alignmentGuide(VerticalAlignment.center) { dimensions in
            isEnabled ? dimensions[.firstTextBaseline] - offset : dimensions[VerticalAlignment.center]
        }
    }
}

extension VerticalAlignment {
    /// The centre of the menu bar value's cap height, so a meter lines up with the digits.
    private enum CapCentre: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    fileprivate static let capCentre = VerticalAlignment(CapCentre.self)
}
