import SwiftUI

/// The search, which list is shown, which kind, the queue and the settings: macOS's own controls, on its own glass
/// from macOS 26 on, as in a toolbar.
struct TopRow: View {
    @Bindable var model: PanelModel
    @Binding var isQueueOpen: Bool
    let openSettings: () -> Void

    /// As between the groups of a toolbar.
    private static let gap: CGFloat = 8

    var body: some View {
        GlassGroup {
            HStack(spacing: Self.gap) {
                SearchField(model: model).frame(width: 220).modifier(OwnGlass())
                HStack(spacing: Self.gap) {
                    lists
                    add
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Self.gap) {
                    KindMenu(kind: $model.kind)
                    queue
                    settings
                }
                .fixedSize()
            }
        }
        .modifier(ToolbarSize())
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 8, trailing: 14))
    }

    private var lists: some View {
        ListPicker(items: items, chosen: model.filter) { [model] in model.filter = $0 }
            .modifier(OwnGlass())
            .padding(.horizontal, -ListScroller.edge.width)
            .padding(.vertical, -ListScroller.edge.height)
    }

    private var items: [ListPicker.Item] {
        [
            ListPicker.Item(filter: .all, name: String(localized: "History", bundle: .module)),
            ListPicker.Item(filter: .pinned, name: String(localized: "Pinned", bundle: .module)),
        ] + model.collections.map { ListPicker.Item(filter: .collection($0.id), name: $0.name, color: $0.color) }
    }

    private var add: some View {
        SignButton(name: Text("New Collection", bundle: .module), symbol: "plus") {
            model.dialog = .newCollection(for: [])
        }
    }

    private var queue: some View {
        Toggle(isOn: $isQueueOpen) {
            Label {
                Text("Queue", bundle: .module)
            } icon: {
                Image(systemName: "text.line.last.and.arrowtriangle.forward")
            }
            // On glass macOS leaves the letters black on the accent color.
            .foregroundStyle(isQueueOpen ? Color(nsColor: .alternateSelectedControlTextColor) : .primary)
        }
        .toggleStyle(.button)
        .modifier(GlassButton())
    }

    private var settings: some View {
        SignButton(
            name: Text("Clipboard Settings", bundle: .module), symbol: "gearshape", action: openSettings)
    }
}

/// A button with a sign, and a name for its tooltip and VoiceOver.
private struct SignButton: View {
    let name: Text
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if #available(macOS 26, *) {
                // All of one size, as the circle around it follows the sign.
                Image(systemName: symbol).frame(width: 16, height: 16)
            } else {
                Image(systemName: symbol).font(.system(size: 15)).frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
        }
        .modifier(GlassButton(shape: .circle, before: .borderless))
        .help(name)
        .accessibilityLabel(name)
    }
}

// MARK: Glass

/// The height of the controls in a toolbar.
private struct ToolbarSize: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.controlSize(.extraLarge).buttonBorderShape(.capsule)
        } else {
            content.controlSize(.large)
        }
    }
}

/// Lets macOS draw the glass of all controls in it in one go.
private struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) { GlassEffectContainer { content } } else { content }
    }
}

/// Glass for a search field and for tabs.
///
/// On macOS 27 they draw their own as soon as they are in a place for glass, as in a toolbar. That is all they are told
/// here: with `.regular` there would be two layers.
private struct OwnGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 27, *) {
            content.glassEffect(.identity, in: .capsule)
        } else if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content
        }
    }
}

/// The glass style for buttons, and before macOS 26 the style `before`.
private struct GlassButton: ViewModifier {
    enum Before { case bordered, borderless }

    var shape = ButtonBorderShape.capsule
    var before = Before.bordered

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.buttonStyle(.glass).buttonBorderShape(shape)
        } else {
            switch before {
            case .bordered: content
            case .borderless: content.buttonStyle(.borderless)
            }
        }
    }
}
