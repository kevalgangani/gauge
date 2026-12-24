import GaugeUI
import SwiftUI

/// What can be added to a list of menu bar items: each item with what it reads now, ticked when
/// the list has it. A ticked one is added again in its next style.
struct AddItemPopover: View {
    let items: [MenuBarItem]
    let isShown: (MenuBarItem) -> Bool
    let canAdd: (MenuBarItem) -> Bool
    let add: (MenuBarItem) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if items.count > Self.rowsWithoutScrolling {
                ScrollView { rows }
                    .frame(height: Self.scrolledHeight)
            } else {
                rows
            }
            if items.contains(where: isShown) {
                Divider().padding(.vertical, 4)
                Text("Pick a ticked one to add it again in another style.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 2)
            }
        }
        .padding(8)
        .frame(width: 340)
    }

    /// A longer list scrolls, so the popover stays on the screen.
    private static let rowsWithoutScrolling = 14
    private static let scrolledHeight: CGFloat = 340

    private var rows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(items) { item in
                row(item)
            }
        }
    }

    private func row(_ item: MenuBarItem) -> some View {
        let isShown = isShown(item)
        let value = item.isPresent ? item.reading().valueText : String(localized: "Not connected")
        return Button {
            add(item)
            dismiss()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .opacity(isShown ? 1 : 0)
                    .frame(width: 16)
                Text(item.title).foregroundStyle(.primary)
                Spacer(minLength: 12)
                if let value {
                    Text(verbatim: value).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 22)
            .contentShape(.rect)
        }
        .buttonStyle(.accessoryBar)
        .disabled(!canAdd(item))
        .accessibilityLabel(Text(item.title))
        .accessibilityValue(Text(verbatim: value ?? ""))
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}
