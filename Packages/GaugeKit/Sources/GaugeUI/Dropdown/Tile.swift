import SwiftUI

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// The column of sections in a ``DropdownContainer``.
    static var dropdownSections: Self { .named("dropdownSections") }
}

extension View {
    /// Draws the hairline between this section and the one above it, from edge to edge.
    ///
    /// The first section has none above it but the header. There the hairline shows only with
    /// `showsBelowHeader`: a section title is set off from the dropdown's own, while a ring or a
    /// slider carries straight on.
    func sectionHairline(showsBelowHeader: Bool) -> some View {
        overlay(alignment: .top) {
            Divider()
                .padding(.horizontal, -DropdownContainer<EmptyView, EmptyView>.inset)
                .visualEffect { content, proxy in
                    let isFirst = proxy.frame(in: .dropdownSections).minY < 1
                    return content.opacity(isFirst && !showsBelowHeader ? 0 : 1)
                }
        }
    }
}

/// A section of a dropdown: a hairline from edge to edge, a small title with an optional control
/// or note at its right, and the content, straight on the popover's own material.
///
/// The space at its sides comes from ``DropdownContainer``. Right under the header a section without a
/// title has no hairline unless it asks for one. In a Combined summary (`\.isDropdownSummary`) the
/// Combined dropdown separates the modules, so the hairline and the space above and below are left out.
public struct Tile<Accessory: View, Content: View>: View {
    private let title: LocalizedStringResource?
    /// Whether there is a title row at all.
    private let hasTitleRow: Bool
    /// Whether a hairline separates it from the header when it is the first section.
    private let isSetOffFromHeader: Bool
    private let accessory: Accessory
    private let content: Content
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.isDropdownSummary) private var isSummary

    private init(
        title: LocalizedStringResource?, hasTitleRow: Bool, isSetOffFromHeader: Bool, accessory: Accessory,
        content: Content
    ) {
        self.title = title
        self.hasTitleRow = hasTitleRow
        self.isSetOffFromHeader = isSetOffFromHeader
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
        self.init(
            title: title, hasTitleRow: true, isSetOffFromHeader: true, accessory: accessory(), content: content())
    }

    /// The space between the title and the contents' parts.
    static var spacing: CGFloat { 7 }

    /// The section.
    public var body: some View {
        if isSummary {
            section
        } else {
            section
                .padding(.top, 9)
                .padding(.bottom, 11)
                .sectionHairline(showsBelowHeader: isSetOffFromHeader)
        }
    }

    private var section: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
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
    ///   - isSetOffFromHeader: Whether a hairline separates the section from the header when it is the
    ///     first one, for a list without a title, such as the Bluetooth devices. With a title it always
    ///     does.
    ///   - content: The section's contents.
    public init(
        title: LocalizedStringResource?, qualifier: String? = nil, isSetOffFromHeader: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: title, hasTitleRow: title != nil || qualifier != nil,
            isSetOffFromHeader: isSetOffFromHeader || title != nil || qualifier != nil,
            accessory: qualifier.map { Text(verbatim: $0) }, content: content())
    }
}
