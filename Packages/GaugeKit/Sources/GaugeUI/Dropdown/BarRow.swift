import SwiftUI

/// A name, its value and a bar showing how full it is, such as a disk, a device or a fan.
///
/// The bar stands under the name, with room for a button after the name and two captions under the
/// bar. ``init(name:value:symbolName:button:)`` leaves the bar out. ``init(inline:value:fraction:color:)``
/// puts name, bar and value on one line instead.
/// VoiceOver reads the row as one element and reaches the button as one of its own.
public struct BarRow<Accessory: View>: View {
    private let name: String
    private let value: String
    private let fraction: Double?
    private let color: Color
    private let leading: String?
    private let trailing: String?
    private let symbolName: String?
    private let isInline: Bool
    private var hasBar = true
    private let accessory: Accessory
    @Environment(\.inlineNameWidth) private var inlineNameWidth

    /// Creates a row with a button after the name, such as a disk's Eject.
    ///
    /// - Parameters:
    ///   - name: The name, already localized; cut short when it is too long.
    ///   - value: The formatted value at the right edge.
    ///   - fraction: How full the bar is, 0...1; `nil` draws it empty and dimmed.
    ///   - color: The bar's colour; use a ``GaugeColor`` member or the dropdown's palette.
    ///   - leading: A caption under the bar's start, for example "External".
    ///   - trailing: A caption under the bar's end, for example "1.86 of 2 TB used".
    ///   - symbolName: The symbol before the name.
    ///   - accessory: The button after the name.
    public init(
        name: String, value: String, fraction: Double?, color: Color, leading: String? = nil,
        trailing: String? = nil, symbolName: String? = nil, @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            name: name, value: value, fraction: fraction, color: color, leading: leading, trailing: trailing,
            symbolName: symbolName, isInline: false, accessory: accessory())
    }

    private init(
        name: String, value: String, fraction: Double?, color: Color, leading: String?, trailing: String?,
        symbolName: String?, isInline: Bool, accessory: Accessory
    ) {
        self.name = name
        self.value = value
        self.fraction = fraction
        self.color = color
        self.leading = leading
        self.trailing = trailing
        self.symbolName = symbolName
        self.isInline = isInline
        self.accessory = accessory
    }

    /// The row.
    public var body: some View {
        if isInline {
            InlineBarLayout(widestName: inlineNameWidth) {
                nameText.background { InlineNameWidth(name: nameText) }
                bar
                valueText
            }
            .modifier(BarRowAccessibility(texts: spokenTexts))
        } else if !hasBar {
            HStack(spacing: 7) {
                nameLine.modifier(BarRowAccessibility(texts: spokenTexts))
                Spacer(minLength: 1)
                Text(verbatim: value)
                    .monospacedDigit().foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                    .accessibilityHidden(true)
                accessory
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 0) {
                    nameLine.modifier(BarRowAccessibility(texts: spokenTexts))
                    accessory
                    Spacer(minLength: 8)
                    valueText.layoutPriority(1).accessibilityHidden(true)
                }
                bar
                if leading != nil || trailing != nil { captions }
            }
        }
    }

    /// Creates a row without a bar, for something that has no fullness to show, such as a disk that
    /// isn't mounted. The value is quieter and `button` stands after it.
    ///
    /// The other parameters are those of
    /// ``init(name:value:fraction:color:leading:trailing:symbolName:accessory:)``.
    public init(name: String, value: String, symbolName: String? = nil, @ViewBuilder button: () -> Accessory) {
        self.init(
            name: name, value: value, fraction: nil, color: .clear, leading: nil, trailing: nil,
            symbolName: symbolName, isInline: false, accessory: button())
        hasBar = false
    }

    private var nameText: some View { Text(verbatim: name).lineLimit(1).truncationMode(.middle) }

    private var nameLine: some View {
        HStack(spacing: 7) {
            if let symbolName {
                DropdownSymbol(name: symbolName)
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
            }
            nameText.fontWeight(.medium)
        }
    }

    private var valueText: some View { RowValue(text: value) }

    private var bar: some View { CapacityBar(fraction: fraction, color: color).accessibilityHidden(true) }

    private var captions: some View {
        HStack(spacing: 8) {
            Text(verbatim: leading ?? "")
            Spacer(minLength: 0)
            Text(verbatim: trailing ?? "").monospacedDigit().layoutPriority(1)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private var spokenTexts: [String] {
        [name, ValueRow.spokenText(value)] + [leading, trailing].compactMap(\.self)
    }
}

extension BarRow where Accessory == EmptyView {
    /// Creates a row without a button; the parameters are those of
    /// ``init(name:value:fraction:color:leading:trailing:symbolName:accessory:)``.
    public init(
        name: String, value: String, fraction: Double?, color: Color, leading: String? = nil,
        trailing: String? = nil, symbolName: String? = nil
    ) {
        self.init(
            name: name, value: value, fraction: fraction, color: color, leading: leading, trailing: trailing,
            symbolName: symbolName, isInline: false, accessory: EmptyView())
    }

    /// Creates a row with its bar between a short name and the value, for parts of one thing listed
    /// together, such as a Mac's fans. The bars of all such rows of a dropdown start in one column, as
    /// wide as the widest name.
    ///
    /// - Parameters:
    ///   - name: A short name, already localized, for example "Fan 1".
    ///   - value: The formatted value at the right edge.
    ///   - fraction: How full the bar is, 0...1; `nil` draws it empty and dimmed.
    ///   - color: The bar's colour.
    public init(inline name: String, value: String, fraction: Double?, color: Color) {
        self.init(
            name: name, value: value, fraction: fraction, color: color, leading: nil, trailing: nil,
            symbolName: nil, isInline: true, accessory: EmptyView())
    }
}

/// Reads the whole row where its name is, so a button after the name keeps its own element.
private struct BarRowAccessibility: ViewModifier {
    let texts: [String]

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: texts.formatted(.list(type: .and, width: .narrow))))
    }
}

/// Places a name, a bar and a value on one line. The bar starts after the names' column and ends in
/// the same place whatever the texts are, so the bars of a list line up.
private struct InlineBarLayout: Layout {
    /// The widest name of the dropdown's rows; zero until they were laid out once.
    let widestName: CGFloat

    /// The names' column, in parts of the row's width: what short names take, and the most it can grow
    /// to for long ones.
    private static let barStart = 0.2...0.4
    private static let barEnd = 0.68
    private static let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let nameWidth = max(widestName, subviews[0].sizeThatFits(.unspecified).width)
        let column = min(
            max(nameWidth + Self.spacing, bounds.width * Self.barStart.lowerBound),
            bounds.width * Self.barStart.upperBound)
        let start = bounds.minX + column
        let end = bounds.minX + bounds.width * Self.barEnd
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: column - Self.spacing, height: bounds.height))
        subviews[1].place(
            at: CGPoint(x: start, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: end - start, height: nil))
        subviews[2].place(
            at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
            proposal: ProposedViewSize(width: bounds.maxX - end - Self.spacing, height: bounds.height))
    }
}

// MARK: - One column for the names of inline rows

extension EnvironmentValues {
    /// The widest name of the dropdown's rows with a bar beside it.
    @Entry fileprivate var inlineNameWidth: CGFloat = 0
}

/// Says how wide a row's name is when nothing cuts it.
private struct InlineNameWidth<Name: View>: View {
    let name: Name

    var body: some View {
        name.fixedSize().hidden().background {
            GeometryReader { Color.clear.preference(key: WidestInlineName.self, value: $0.size.width) }
        }
    }
}

private struct WidestInlineName: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Lets the bars of every row made with ``BarRow/init(inline:value:fraction:color:)`` in a view start
/// in one column.
struct InlineBarColumn: ViewModifier {
    @State private var widestName: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.inlineNameWidth, widestName)
            .onPreferenceChange(WidestInlineName.self) { widestName = $0 }
    }
}
