import SwiftUI

/// The search, which list is shown, which kind, the queue and the settings.
struct TopRow: View {
    @Bindable var model: PanelModel
    @Binding var isQueueOpen: Bool
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SearchField(model: model).frame(width: 220)
            lists.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                types
                Toggle(isOn: $isQueueOpen) {
                    Label {
                        Text("Queue", bundle: .module)
                    } icon: {
                        Image(systemName: "text.line.last.and.arrowtriangle.forward")
                    }
                }
                .toggleStyle(.button)
                Button(action: openSettings) {
                    Image(systemName: "gearshape").font(.system(size: 15)).frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help(Text("Clipboard Settings", bundle: .module))
                .accessibilityLabel(Text("Clipboard Settings", bundle: .module))
            }
            .fixedSize()
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 14))
    }

    private var types: some View {
        Picker(selection: $model.kind) {
            Text("All types", bundle: .module).tag(ClipKind?.none)
            Divider()
            Text("Texts", bundle: .module).tag(ClipKind?.some(.text))
            Text("Links", bundle: .module).tag(ClipKind?.some(.link))
            Text("Images", bundle: .module).tag(ClipKind?.some(.image))
            Text("Files", bundle: .module).tag(ClipKind?.some(.files))
            Text("Colors", bundle: .module).tag(ClipKind?.some(.color))
        } label: {
            Text("Type", bundle: .module)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }

    /// The lists scroll when they don't fit, and the button after them is always there.
    private var lists: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                buttons
                add
            }
            HStack(spacing: 2) {
                ScrollViewReader { row in
                    ScrollView(.horizontal) { HStack(spacing: 2) { buttons } }
                        .scrollIndicators(.never)
                        .onChange(of: model.filter) { _, filter in row.scrollTo(ListID(filter)) }
                }
                add
            }
        }
    }

    /// What a list is found by in the row.
    private struct ListID: Hashable {
        let collection: Int64?
        let isPinned: Bool

        init(_ filter: ClipFilter) {
            if case .collection(let id) = filter { collection = id } else { collection = nil }
            isPinned = filter == .pinned
        }
    }

    @ViewBuilder private var buttons: some View {
        list(.all, String(localized: "History", bundle: .module))
        list(.pinned, String(localized: "Pinned", bundle: .module))
        ForEach(model.collections) { list(.collection($0.id), $0.name, color: Color(nsColor: $0.color.native)) }
    }

    private func list(_ filter: ClipFilter, _ name: String, color: Color? = nil) -> some View {
        let isChosen = model.filter == filter
        return Button {
            model.filter = filter
        } label: {
            HStack(spacing: 6) {
                if let color {
                    Circle().fill(color).frame(width: 9, height: 9)
                        // On the color of a chosen one it couldn't be told apart.
                        .overlay { if isChosen { Circle().strokeBorder(.white, lineWidth: 1.5).padding(-1.5) } }
                }
                Text(verbatim: name).lineLimit(1).frame(maxWidth: 180).fixedSize()
            }
        }
        .buttonStyle(ListButtonStyle(isChosen: isChosen))
        .id(ListID(filter))
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var add: some View {
        Button {
            model.dialog = .newCollection(for: [])
        } label: {
            Image(systemName: "plus").frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(Text("New Collection", bundle: .module))
        .accessibilityLabel(Text("New Collection", bundle: .module))
    }
}

/// A list's name, on the accent color when it is the one that is shown.
private struct ListButtonStyle: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        configuration.label
            .fontWeight(isChosen ? .medium : .regular)
            .foregroundStyle(isChosen ? .white : .primary)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: shape)
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
