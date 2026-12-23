import SwiftUI

/// Lets the user pick one of several looks from pictures of them: tiles with a name below, the
/// chosen one outlined.
///
/// It is a radio group for VoiceOver and the keyboard: one stop for Tab, where the arrow keys move
/// the choice.
public struct PicturePicker<Choice: Identifiable, Picture: View>: View {
    private let title: Text
    private let choices: [Choice]
    private let selected: Choice.ID?
    private let unavailable: Set<Choice.ID>
    private let columns: Int
    private let tileHeight: CGFloat
    private let name: (Choice) -> Text
    private let select: (Choice) -> Void
    private let picture: (Choice) -> Picture
    @Environment(\.layoutDirection) private var layoutDirection

    /// Creates a picker.
    ///
    /// - Parameters:
    ///   - title: What is chosen, for VoiceOver; the form's own label says it on screen.
    ///   - choices: The tiles, in order.
    ///   - selected: The id of the chosen one.
    ///   - unavailable: The ids of those that can't be picked now; they are dimmed.
    ///   - columns: How many tiles are in a row, at least one.
    ///   - tileHeight: The height of a picture.
    ///   - name: What a choice is called.
    ///   - select: Called with the choice the user picks.
    ///   - picture: What a choice looks like, centred in its tile.
    public init(
        _ title: Text, choices: [Choice], selected: Choice.ID?, unavailable: Set<Choice.ID> = [], columns: Int,
        tileHeight: CGFloat = 44, name: @escaping (Choice) -> Text, select: @escaping (Choice) -> Void,
        @ViewBuilder picture: @escaping (Choice) -> Picture
    ) {
        self.title = title
        self.choices = choices
        self.selected = selected
        self.unavailable = unavailable
        self.columns = max(columns, 1)
        self.tileHeight = tileHeight
        self.name = name
        self.select = select
        self.picture = picture
    }

    /// The tiles.
    public var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns), spacing: 12
        ) {
            ForEach(choices) { choice in
                tile(choice)
            }
        }
        .focusable(interactions: .activate)
        .onMoveCommand(perform: move)
        .accessibilityRepresentation { radioGroup }
        // One element, so the group is what carries the title.
        .accessibilityElement(children: .contain)
    }

    private func isAvailable(_ choice: Choice) -> Bool {
        choice.id == selected || !unavailable.contains(choice.id)
    }

    private func move(_ direction: MoveCommandDirection) {
        let blocked = choices.indices.filter { !isAvailable(choices[$0]) }
        let layout = PicturePickerLayout(
            count: choices.count, columns: columns, unavailable: Set(blocked), direction: layoutDirection)
        let index = choices.firstIndex { $0.id == selected }
        if let next = layout.index(from: index, towards: direction) { select(choices[next]) }
    }

    private var radioGroup: some View {
        let selection = Binding(
            get: { selected },
            set: { id in
                if let choice = choices.first(where: { $0.id == id }) { select(choice) }
            })
        return Picker(selection: selection) {
            ForEach(choices) { choice in
                name(choice)
                    .tag(Optional(choice.id))
                    .selectionDisabled(!isAvailable(choice))
            }
        } label: {
            title
        }
        .pickerStyle(.radioGroup)
        .labelsHidden()
    }

    // MARK: - Tiles

    private func tile(_ choice: Choice) -> some View {
        let isSelected = choice.id == selected
        return Button {
            select(choice)
        } label: {
            VStack(spacing: 5) {
                framed(picture(choice), isSelected: isSelected)
                name(choice)
                    .font(.callout)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The group is what Tab stops at.
        .focusable(false)
        .disabled(!isAvailable(choice))
    }

    private func framed(_ picture: some View, isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return
            picture
            .frame(maxWidth: .infinity)
            .frame(height: tileHeight)
            .background(.fill.quinary, in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator),
                    lineWidth: isSelected ? 2.5 : 1)
            }
    }
}

/// Where the arrow keys go in the tiles of a ``PicturePicker``: `count` of them, `columns` in a row.
struct PicturePickerLayout {
    let count: Int
    /// Fewer than one count as one.
    let columns: Int
    /// The places of tiles that can't be picked.
    let unavailable: Set<Int>
    /// Which way the tiles run. The arrow keys say where they point, not forward and back.
    var direction = LayoutDirection.leftToRight

    /// The place reached from `index`, or nil to stay. Left and right go to the next tile there that
    /// can be picked, also into the next row; up and down keep to their column. Without a tile to
    /// start from, the keys that go on reach the first one, and those that go back the last.
    func index(from index: Int?, towards direction: MoveCommandDirection) -> Int? {
        let forward: MoveCommandDirection = self.direction == .leftToRight ? .right : .left
        guard let index else {
            let places = (0..<count).filter { !unavailable.contains($0) }
            return direction == forward || direction == .down ? places.first : places.last
        }
        let columns = max(columns, 1)
        return switch direction {
        case .left, .right:
            if direction == forward {
                stride(from: index + 1, to: count, by: 1).first { !unavailable.contains($0) }
            } else {
                stride(from: index - 1, through: 0, by: -1).first { !unavailable.contains($0) }
            }
        case .up: place(index - columns)
        case .down: place(index + columns)
        @unknown default: nil
        }
    }

    private func place(_ index: Int) -> Int? {
        (0..<count).contains(index) && !unavailable.contains(index) ? index : nil
    }
}
