import AppKit
import SwiftUI

/// The system's pop-up button that limits the list to one kind.
struct KindMenu: View {
    @Binding var kind: ClipKind?

    var body: some View {
        if #available(macOS 26, *) {
            GlassPopUp(kind: kind) { kind = $0 }.fixedSize().glassEffect(.regular.interactive(), in: .capsule)
        } else {
            Picker(selection: $kind) {
                Text(Self.name(of: nil)).tag(ClipKind?.none)
                Divider()
                ForEach(Self.kinds, id: \.self) { Text(Self.name(of: $0)).tag(ClipKind?.some($0)) }
            } label: {
                Text("Type", bundle: .module)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
    }

    /// In the order of the menu.
    fileprivate static let kinds: [ClipKind] = [.text, .link, .image, .files, .color]

    fileprivate static func name(of kind: ClipKind?) -> LocalizedStringResource {
        switch kind {
        case nil: LocalizedStringResource("All Types", bundle: .clipboardFeature)
        case .text: LocalizedStringResource("Text", bundle: .clipboardFeature)
        case .link: LocalizedStringResource("Links", bundle: .clipboardFeature)
        case .image: LocalizedStringResource("Images", bundle: .clipboardFeature)
        case .files: LocalizedStringResource("Files", bundle: .clipboardFeature)
        case .color: LocalizedStringResource("Colors", bundle: .clipboardFeature)
        }
    }
}

/// The button without a border, for glass. SwiftUI's menus don't take the glass style, and keep a gray ground on it.
@available(macOS 26, *)
private struct GlassPopUp: NSViewRepresentable {
    let kind: ClipKind?
    let choose: (ClipKind?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PopUpArea {
        let area = PopUpArea()
        let button = area.button
        button.isBordered = false
        let name = String(localized: "Type", bundle: .module)
        button.setAccessibilityLabel(name)
        button.cell?.setAccessibilityLabel(name)
        button.addItem(withTitle: String(localized: KindMenu.name(of: nil)))
        button.menu?.addItem(.separator())
        for kind in KindMenu.kinds {
            button.addItem(withTitle: String(localized: KindMenu.name(of: kind)))
            button.lastItem?.representedObject = kind
        }
        button.target = context.coordinator
        button.action = #selector(Coordinator.chose(_:))
        return area
    }

    func updateNSView(_ area: PopUpArea, context: Context) {
        context.coordinator.choose = choose
        let place = area.button.itemArray.firstIndex {
            !$0.isSeparatorItem && $0.representedObject as? ClipKind == kind
        }
        if let place, place != area.button.indexOfSelectedItem { area.button.selectItem(at: place) }
        // Not while a dialog is open. SwiftUI doesn't tell the controls in a view.
        area.button.isEnabled = context.environment.isEnabled
    }

    @MainActor
    final class Coordinator: NSObject {
        var choose: (ClipKind?) -> Void = { _ in }

        @objc func chose(_ button: NSPopUpButton) { choose(button.selectedItem?.representedObject as? ClipKind) }
    }
}

/// The button and the glass around it, all of which opens the menu.
private final class PopUpArea: NSView {
    /// As the height of the other controls in the row.
    private static let height: CGFloat = 36
    /// Before the name. The button has some room of its own.
    private static let margin: CGFloat = 8

    let button: NSPopUpButton = KindButton()

    init() {
        super.init(frame: .zero)
        addSubview(button)
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.margin),
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.margin),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) { button.performClick(nil) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Keeps the keyboard in the search field when it is clicked, as the lists do.
private final class KindButton: NSPopUpButton {
    override var acceptsFirstResponder: Bool { super.acceptsFirstResponder && !isClickedInPanel }
}
