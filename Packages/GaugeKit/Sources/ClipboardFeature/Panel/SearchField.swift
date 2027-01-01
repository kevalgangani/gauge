import AppKit
import SwiftUI

/// The system's search field. It has the keyboard as soon as the panel opens.
struct SearchField: NSViewRepresentable {
    let model: PanelModel

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = OpeningSearchField()
        field.controlSize = .large
        field.placeholderString = String(localized: "Search", bundle: .module)
        // VoiceOver reads the cell of a field.
        let name = String(localized: "Search copied items", bundle: .module)
        field.setAccessibilityLabel(name)
        field.cell?.setAccessibilityLabel(name)
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        // Also for the button that empties it.
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed(_:))
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != model.search { field.stringValue = model.search }
        (field as? OpeningSearchField)?.isOpen = model.isOpen
    }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        private let model: PanelModel

        init(_ model: PanelModel) { self.model = model }

        @objc func changed(_ field: NSSearchField) { model.search = field.stringValue }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { changed(field) }
        }
    }
}

/// Takes the keyboard each time the panel opens.
private final class OpeningSearchField: NSSearchField {
    var isOpen = false { didSet { if isOpen, !oldValue { takeKeyboard() } } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if isOpen { takeKeyboard() }
    }

    private func takeKeyboard() { window?.makeFirstResponder(self) }
}
