import SwiftUI

/// The search, which list is shown, which kind, the queue and the settings: macOS's own controls, as in a toolbar.
///
/// The menu and the buttons are on its glass from macOS 26 on, the lists and the search field from 27 on. On 26 those
/// two have only their own look.
struct TopRow: View {
    @Bindable var model: PanelModel
    @Binding var isQueueOpen: Bool
    /// How many items are in the queue.
    let queued: Int
    let openSettings: () -> Void

    @Environment(\.isEnabled) private var isEnabled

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
                HStack(spacing: 5) {
                    Text("Queue", bundle: .module)
                    if queued > 0 { Text(queued, format: .number).monospacedDigit().opacity(0.7) }
                }
            } icon: {
                Image(systemName: "text.line.last.and.arrowtriangle.forward")
            }
            .foregroundStyle(queueColor)
        }
        .toggleStyle(.button)
        .modifier(GlassButton())
        .accessibilityLabel(
            queued > 0 ? Text("Queue, \(queued) items", bundle: .module) : Text("Queue", bundle: .module))
    }

    /// A color that is given, as on glass macOS leaves the letters as they are on the accent color, or when it is off.
    private var queueColor: Color {
        if isQueueOpen { return Color(nsColor: .alternateSelectedControlTextColor) }
        return isEnabled ? .primary : Color(nsColor: .disabledControlTextColor)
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
/// here: with `.regular` there would be two layers. On macOS 26 they have only their usual look. It can't be taken off
/// a segmented control, so glass would lie around it a second time.
private struct OwnGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 27, *) { content.glassEffect(.identity, in: .capsule) } else { content }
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
