import SwiftUI

/// One reading beside the ring of an ``OverviewSection``, such as the uptime.
public struct OverviewRow: Identifiable {
    /// Stable identifier, unique within one overview.
    public let id: String
    /// The symbol drawn before the value; a summary leaves it out.
    public let symbolName: String
    /// The formatted value, for example "4 days, 18 hr"; `nil` shows "—" and reads "No data".
    public let value: String?
    /// What the value is, for example "Uptime".
    public let label: LocalizedStringResource
    /// The colour of the symbol of a value that is a warning, such as a high memory pressure; `nil` for
    /// none.
    public let warning: Color?

    /// Creates a row.
    ///
    /// - Parameters:
    ///   - id: Stable identifier, unique within one overview.
    ///   - symbolName: The symbol before the value; a summary leaves it out.
    ///   - value: The formatted value; `nil` shows "—".
    ///   - label: What the value is.
    ///   - warning: Colours the symbol; in a summary, which has none, a triangle in this colour stands
    ///     before the value. The value keeps the colour of text, as yellow words can't be read on white. It
    ///     has to say what is wrong, as "High" does: colour alone tells nobody who doesn't see it.
    public init(
        id: String, symbolName: String, value: String?, label: LocalizedStringResource, warning: Color? = nil
    ) {
        self.id = id
        self.symbolName = symbolName
        self.value = value
        self.label = label
        self.warning = warning
    }

    /// What VoiceOver reads as the value.
    var spokenValue: String { ValueRow.spokenText(value) }
}

extension EnvironmentValues {
    /// What an ``OverviewSection`` shows above its readings in a Combined summary: the Combined
    /// dropdown's button with the module's name. Not drawn anywhere else.
    @Entry public var overviewTitle: AnyView?
}

/// The first section of a dropdown: usually a ``RingView``, beside up to three readings.
///
/// In a Combined summary (`\.isDropdownSummary`) it shows at most two readings, each on one line
/// with its value at the right edge, under the title it is given (`\.overviewTitle`).
public struct OverviewSection<Leading: View>: View {
    private let rows: [OverviewRow]
    /// Lines of the module's own, in place of rows.
    private let texts: AnyView?
    private let leading: Leading
    private let leadingAlignment: HorizontalAlignment
    @Environment(\.isDropdownSummary) private var isSummary
    @Environment(\.overviewTitle) private var title

    /// Creates an overview.
    ///
    /// - Parameters:
    ///   - rows: The readings, top to bottom; those past the third aren't shown.
    ///   - leadingAlignment: Where `leading` stands in its column: a ring in the middle, texts such as
    ///     Network's speeds at the edge, so they don't move as they change.
    ///   - leading: What stands before them, usually a ``RingView``. It keeps its size, and takes room from
    ///     the readings if it is wider than its column.
    public init(
        rows: [OverviewRow], leadingAlignment: HorizontalAlignment = .center, @ViewBuilder leading: () -> Leading
    ) {
        self.leadingAlignment = leadingAlignment
        self.rows = rows
        self.texts = nil
        self.leading = leading()
    }

    /// Creates an overview whose readings aren't icon rows, such as the Clock's date.
    ///
    /// - Parameters:
    ///   - leading: What stands before them.
    ///   - texts: The readings; a summary shows them under its title.
    public init(@ViewBuilder leading: () -> Leading, @ViewBuilder texts: () -> some View) {
        self.rows = []
        self.texts = AnyView(texts())
        self.leadingAlignment = .center
        self.leading = leading()
    }

    /// The rows there is room for.
    static func displayed(_ rows: [OverviewRow], isSummary: Bool) -> [OverviewRow] {
        Array(rows.prefix(isSummary ? 2 : 3))
    }

    /// The overview.
    public var body: some View {
        let rows = Self.displayed(rows, isSummary: isSummary)
        if isSummary {
            HStack(spacing: Self.columnSpacing) {
                leading.fixedSize().frame(minWidth: Self.summaryLeadingWidth)
                VStack(alignment: .leading, spacing: 2) {
                    if let title { title }
                    texts
                    ForEach(rows) { ValueRow($0) }
                        .environment(\.isQuietRow, true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: Self.columnSpacing) {
                leading.fixedSize()
                    .frame(
                        minWidth: Self.leadingWidth,
                        alignment: Alignment(horizontal: leadingAlignment, vertical: .center))
                VStack(alignment: .leading, spacing: 8) {
                    texts
                    ForEach(rows, content: row)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 6)
            .padding(.bottom, 15)
            .sectionHairline(showsBelowHeader: false)
        }
    }

    private func row(_ row: OverviewRow) -> some View {
        HStack(spacing: 9) {
            DropdownSymbol(name: row.symbolName)
                .foregroundStyle(row.warning.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: ValueRow.displayText(row.value)).font(.body.weight(.semibold)).monospacedDigit()
                // A name longer than its place in some languages, such as "Fan 2, fastest", gets a
                // little smaller before it is cut. The unseen space keeps the line as high as the others.
                ZStack(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                    Text(verbatim: " ").hidden()
                    Text(row.label).foregroundStyle(.secondary).minimumScaleFactor(0.8)
                }
                .font(.subheadline)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(row.label))
        .accessibilityValue(Text(verbatim: row.spokenValue))
    }

    private static var columnSpacing: CGFloat { 14 }
    /// The ring's column, wider than the ring so the readings start near the middle.
    private static var leadingWidth: CGFloat { 120 }
    /// The ring's width in a summary, so the modules' names stand under each other.
    private static var summaryLeadingWidth: CGFloat { 50 }
}

extension DropdownSection {
    /// The ring and the readings beside it, the first section of every dropdown that has one.
    public static let overview = DropdownSection(
        id: "overview", title: LocalizedStringResource("Overview", bundle: .gaugeUI))
}
