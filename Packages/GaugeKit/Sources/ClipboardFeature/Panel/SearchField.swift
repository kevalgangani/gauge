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
        // Not while a dialog is open.
        field.isEnabled = context.environment.isEnabled
        (field as? OpeningSearchField)?.isOpen = model.isOpen
    }

    /// Gives the keyboard to the search field in `view`, with the insertion point after what was typed. False when it
    /// isn't there, or can't be used yet.
    static func takeKeyboard(in view: NSView?) -> Bool {
        guard let view, let field = find(in: view), field.isEnabled, view.window?.makeFirstResponder(field) == true
        else { return false }
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
        return true
    }

    private static func find(in view: NSView) -> OpeningSearchField? {
        view as? OpeningSearchField ?? view.subviews.lazy.compactMap { find(in: $0) }.first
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
