import SwiftUI

/// One reading beside the ring of an ``OverviewSection``, such as the uptime.
public struct OverviewRow: Identifiable {
    /// Stable identifier, unique within one overview.
    public let id: String
    /// The SF Symbol drawn before the value; a summary leaves it out.
    public let symbolName: String
    /// The formatted value, for example "4 days, 18 hr"; `nil` shows "—" and reads "No data".
    public let value: String?
    /// What the value is, for example "Uptime".
    public let label: LocalizedStringResource

    /// Creates a row.
    public init(id: String, symbolName: String, value: String?, label: LocalizedStringResource) {
        self.id = id
        self.symbolName = symbolName
        self.value = value
        self.label = label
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
    private let leading: Leading
    @Environment(\.isDropdownSummary) private var isSummary
    @Environment(\.overviewTitle) private var title

    /// Creates an overview.
    ///
    /// - Parameters:
    ///   - rows: The readings, top to bottom; those past the third aren't shown.
    ///   - leading: What stands before them, usually a ``RingView``.
    public init(rows: [OverviewRow], @ViewBuilder leading: () -> Leading) {
        self.rows = rows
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
                leading
                VStack(alignment: .leading, spacing: 2) {
                    if let title { title }
                    ForEach(rows, content: summaryRow)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: Self.columnSpacing) {
                leading.frame(width: Self.leadingWidth)
                VStack(alignment: .leading, spacing: 8) { ForEach(rows, content: row) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 6)
            .padding(.bottom, 15)
            .sectionHairline(showsBelowHeader: false)
        }
    }

    private func row(_ row: OverviewRow) -> some View {
        HStack(spacing: 9) {
            Image(systemName: row.symbolName)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: ValueRow.displayText(row.value)).font(.body.weight(.semibold)).monospacedDigit()
                Text(row.label).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .modifier(OverviewRowAccessibility(row: row))
    }

    private func summaryRow(_ row: OverviewRow) -> some View {
        HStack(spacing: 8) {
            Text(row.label).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(verbatim: ValueRow.displayText(row.value)).monospacedDigit().layoutPriority(1)
        }
        .font(.callout)
        .lineLimit(1)
        .modifier(OverviewRowAccessibility(row: row))
    }

    private static var columnSpacing: CGFloat { 14 }
    /// The ring's column, wider than the ring so the readings start near the middle.
    private static var leadingWidth: CGFloat { 120 }
}

/// Makes a row one VoiceOver element that reads its label, then its value.
private struct OverviewRowAccessibility: ViewModifier {
    let row: OverviewRow

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(row.label))
            .accessibilityValue(Text(verbatim: row.spokenValue))
    }
}

extension DropdownSection {
    /// The ring and the readings beside it, the first section of every dropdown that has one.
    public static let overview = DropdownSection(
        id: "overview", title: LocalizedStringResource("Overview", bundle: .gaugeUI))
}
