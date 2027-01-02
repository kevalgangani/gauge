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
    /// What deleting it does. It stays as it was when the question opened.
    let consequence: String
    let lost: LostItems
    let delete: @MainActor () -> Void

    @MainActor final class Coordinator {
        fileprivate var question: CollectionAlert?

        fileprivate func close() {
            guard let window = question?.alert.window else { return }
            window.sheetParent?.endSheet(window, returnCode: .cancel)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        guard isPresented else { return coordinator.close() }
        if let question = coordinator.question {
            question.show(lost)
        } else if let window = view.window {
            let question = CollectionAlert(name: name, consequence: consequence, lost: lost)
            coordinator.question = question
            // Not while SwiftUI draws.
            Task {
                let answer = await question.alert.beginSheetModal(for: window)
                coordinator.question = nil
                isPresented = false
                if answer == .alertFirstButtonReturn { delete() }
            }
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.close() }
}

/// How many items are deleted soon after a collection is.
enum LostItems: Equatable {
    case counting
    /// They couldn't be counted.
    case unknown
    case counted(Int)

    init(_ count: Int?) { self = count.map(Self.counted) ?? .unknown }

    var text: String {
        switch self {
        case .counting: String(localized: "Counting items…", bundle: .module)
        case .unknown:
            String(localized: "Some items in History may be deleted soon. You can't undo this.", bundle: .module)
        case .counted(0): String(localized: "No items will be deleted right away.", bundle: .module)
        case .counted(let count):
            String(localized: "\(count) items in History will be deleted soon. You can't undo this.", bundle: .module)
        }
    }

    /// One of each text. Languages have up to six forms for numbers, and these have them all. The last is more than
    /// anyone has.
    static let samples: [LostItems] =
        [.counting, .unknown] + [0, 1, 2, 3, 5, 11, 21, 100, 1_000_000, 888_888_888].map(Self.counted)
}

/// The alert of ``CollectionQuestion``. Its last line changes while it is open, and nothing moves for that: a click
/// that is meant for Cancel would hit the other button.
@MainActor
final class CollectionAlert {
    let alert = NSAlert()
    /// Below the text of the alert, as high as the longest text needs.
    private let line = NSTextField(wrappingLabelWithString: "")

    init(name: String, consequence: String, lost: LostItems, samples: [String] = LostItems.samples.map(\.text)) {
        alert.messageText = String(localized: "Delete “\(name)”?", bundle: .module)
        alert.informativeText = consequence
        alert.addButton(withTitle: String(localized: "Delete Collection", bundle: .module)).hasDestructiveAction = true
        // Escape, in any language.
        alert.addButton(withTitle: String(localized: "Cancel", bundle: .module)).keyEquivalent = "\u{1B}"
        addLine(for: samples)
        line.stringValue = lost.text
    }

    /// Says `lost` from now on, aloud too: VoiceOver has read the alert by then.
    func show(_ lost: LostItems) {
        let text = lost.text
        guard line.stringValue != text else { return }
        line.stringValue = text
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(
            element: alert.window, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    private func addLine(for samples: [String]) {
        alert.layout()
        // As wide as the text above it and in the same type, which depends on the version of macOS.
        let above = alert.window.contentView.flatMap { textField(saying: alert.informativeText, in: $0) }
        line.font = above?.font ?? .systemFont(ofSize: NSFont.smallSystemFontSize)
        line.alignment = above?.alignment ?? .natural
        line.textColor = above?.textColor ?? .labelColor
        line.isSelectable = false
        let bounds = CGRect(x: 0, y: 0, width: above?.frame.width ?? 220, height: .greatestFiniteMagnitude)
        let heights = samples.map { text in
            line.stringValue = text
            return line.cell?.cellSize(forBounds: bounds).height ?? 0
        }
        line.frame.size = CGSize(width: bounds.width, height: (heights.max() ?? 0).rounded(.up))
        alert.accessoryView = line
        alert.layout()
    }

    private func textField(saying text: String, in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.stringValue == text { return field }
        return view.subviews.lazy.compactMap { self.textField(saying: text, in: $0) }.first
    }
}
