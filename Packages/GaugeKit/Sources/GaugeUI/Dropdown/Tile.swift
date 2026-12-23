import SwiftUI

/// A section of a dropdown: a hairline from edge to edge, a small title with an optional control
/// or note at its right, and the content, straight on the popover's own material.
///
/// The space at its sides comes from ``DropdownContainer``. In a Combined summary
/// (`\.isDropdownSummary`) the Combined dropdown separates the modules, so the hairline and the
/// space above and below are left out.
public struct Tile<Accessory: View, Content: View>: View {
    private let title: LocalizedStringResource?
    /// Whether there is a title row at all.
    private let hasTitleRow: Bool
    private let accessory: Accessory
    private let content: Content
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.isDropdownSummary) private var isSummary

    private init(title: LocalizedStringResource?, hasTitleRow: Bool, accessory: Accessory, content: Content) {
        self.title = title
        self.hasTitleRow = hasTitleRow
        self.accessory = accessory
        self.content = content
    }

    /// Creates a section with a control beside its title, such as a graph's range menu.
    ///
    /// - Parameters:
    ///   - title: The section's title, for example "Top processes"; `nil` for none.
    ///   - accessory: The control at the right of the title, in the title's size and colour.
    ///   - content: The section's contents.
    public init(
        title: LocalizedStringResource?, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content
    ) {
        self.init(title: title, hasTitleRow: true, accessory: accessory(), content: content())
    }

    /// The section.
    public var body: some View {
        if isSummary {
            section
        } else {
            section
                .padding(.top, 9)
                .padding(.bottom, 11)
                .overlay(alignment: .top) {
                    Divider().padding(.horizontal, -DropdownContainer<EmptyView, EmptyView>.inset)
                }
        }
    }

    private var section: some View {
        VStack(alignment: .leading, spacing: 7) {
            if hasTitleRow {
                titleRow
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleRow: some View {
        HStack(spacing: 0) {
            if let title {
                Text(title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            accessory
        }
        .font(.subheadline)
        .lineLimit(1)
        .foregroundStyle(titleStyle)
    }

    /// The secondary label colour, or the user's Section Titles colour.
    private var titleStyle: AnyShapeStyle {
        palette.override(DropdownColorWell.sectionTitlesID).map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary)
    }
}

extension Tile where Accessory == Text? {
    /// Creates a section with an optional note beside its title.
    ///
    /// - Parameters:
    ///   - title: The section's title, for example "Top processes"; `nil` for none.
    ///   - qualifier: Optional right-aligned text beside the title, already localized.
    ///   - content: The section's contents.
    public init(
        title: LocalizedStringResource?, qualifier: String? = nil, @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: title, hasTitleRow: title != nil || qualifier != nil,
            accessory: qualifier.map { Text(verbatim: $0) }, content: content())
    }
}
