import AppKit
import SwiftUI

/// macOS's search field, with the focus as soon as it shows. SwiftUI has none outside a toolbar.
/// The arrow keys, Return and Escape go to the list under it.
struct CitySearchField: NSViewRepresentable {
    @Binding var text: String
    /// One result down (1) or up (-1).
    let move: (Int) -> Void
    let submit: () -> Void
    let cancel: () -> Void

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        var field: CitySearchField

        init(_ field: CitySearchField) { self.field = field }

        func controlTextDidChange(_ notification: Notification) {
            field.text = (notification.object as? NSSearchField)?.stringValue ?? ""
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): field.move(1)
            case #selector(NSResponder.moveUp(_:)): field.move(-1)
            case #selector(NSResponder.insertNewline(_:)): field.submit()
            // Or the first Escape would only empty the field.
            case #selector(NSResponder.cancelOperation(_:)): field.cancel()
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = FocusedSearchField()
        let prompt = String(localized: "Search Cities", bundle: .module)
        field.placeholderString = prompt
        field.setAccessibilityLabel(prompt)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ view: NSSearchField, context: Context) {
        context.coordinator.field = self
        if view.stringValue != text { view.stringValue = text }
    }

    private final class FocusedSearchField: NSSearchField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.initialFirstResponder = self
            // Once more when the popover is done setting itself up.
            RunLoop.main.perform { [weak self] in
                MainActor.assumeIsolated { _ = self?.window?.makeFirstResponder(self) }
            }
        }
    }
}
