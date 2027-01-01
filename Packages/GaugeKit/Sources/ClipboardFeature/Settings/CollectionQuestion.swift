import AppKit
import SwiftUI

/// The system's question before a collection is deleted, over the window this view is in.
///
/// SwiftUI's `confirmationDialog` shows the same alert, but keeps the words it opened with. This one says what is so
/// now.
struct CollectionQuestion: NSViewRepresentable {
    /// Whether it is open. It closes by itself.
    @Binding var isPresented: Bool
    /// The name of the collection.
    let name: String
    /// What deleting it does.
    let consequence: String
    let delete: @MainActor () -> Void

    @MainActor final class Coordinator {
        fileprivate var alert: NSAlert?

        fileprivate func close() {
            guard let window = alert?.window else { return }
            window.sheetParent?.endSheet(window, returnCode: .cancel)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        guard isPresented else { return coordinator.close() }
        if let alert = coordinator.alert {
            guard alert.informativeText != consequence else { return }
            alert.informativeText = consequence
            alert.layout()
        } else if let window = view.window {
            let alert = makeAlert()
            coordinator.alert = alert
            // Not while SwiftUI draws.
            Task {
                let answer = await alert.beginSheetModal(for: window)
                coordinator.alert = nil
                isPresented = false
                if answer == .alertFirstButtonReturn { delete() }
            }
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.close() }

    private func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete “\(name)”?", bundle: .module)
        alert.informativeText = consequence
        alert.addButton(withTitle: String(localized: "Delete Collection", bundle: .module)).hasDestructiveAction = true
        let cancel = alert.addButton(withTitle: String(localized: "Cancel", bundle: .module))
        // Escape, in any language.
        cancel.keyEquivalent = "\u{1B}"
        return alert
    }
}
