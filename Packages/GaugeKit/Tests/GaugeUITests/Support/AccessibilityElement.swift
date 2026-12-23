import AppKit
import SwiftUI

/// One element of what a view offers to VoiceOver, for tests that check it.
///
/// SwiftUI's elements answer AppKit's accessibility messages without conforming to its protocol in
/// Swift, so they are read by selector.
@MainActor
struct AccessibilityElement {
    private let object: NSObject

    var role: String { value("accessibilityRole") as? String ?? "" }
    var label: String { value("accessibilityLabel") as? String ?? "" }
    var isEnabled: Bool { object.value(forKey: "accessibilityEnabled") as? Bool ?? false }
    /// Its place on the screen.
    var frame: CGRect { (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .null }
    /// The names of its custom actions, such as Move Up.
    var actionNames: Set<String> { Set(actions.map(\.name)) }

    /// Itself and everything below it.
    var all: [AccessibilityElement] {
        let children = value("accessibilityChildren") as? [NSObject] ?? []
        return [self] + children.flatMap { AccessibilityElement(object: $0).all }
    }

    /// The first element below with this role and, when given, this label.
    func first(_ role: NSAccessibility.Role, label: String? = nil) -> AccessibilityElement? {
        all.first { $0.role == role.rawValue && (label == nil || $0.label == label) }
    }

    /// Runs the custom action called `name`. False when there is none.
    func perform(_ name: String) -> Bool {
        actions.first { $0.name == name }?.handler?() ?? false
    }

    /// Moves a slider one step up, as VoiceOver does.
    func increment() {
        object.perform(NSSelectorFromString("accessibilityPerformIncrement"))
    }

    private var actions: [NSAccessibilityCustomAction] {
        value("accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? []
    }

    private func value(_ name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue()
    }

    private init(object: NSObject) {
        self.object = object
    }

    /// `rows` in a grouped form in a window, as Settings shows them, with VoiceOver's view of them
    /// ready. Keep the window while using its elements.
    static func host(_ rows: some View) -> (window: NSWindow, root: AccessibilityElement) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: Form { rows }.formStyle(.grouped))
        window.contentView = view
        // SwiftUI builds the elements only once an assistive app is there; this is how one says so.
        NSApplication.shared.perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        view.layoutSubtreeIfNeeded()
        return (window, AccessibilityElement(object: view))
    }
}
