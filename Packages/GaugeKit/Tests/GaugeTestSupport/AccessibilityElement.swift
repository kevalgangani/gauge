import AppKit
import SwiftUI

/// One element of what a view offers to VoiceOver, for tests that check it.
///
/// SwiftUI's elements answer AppKit's accessibility messages without conforming to its protocol in
/// Swift, so they are read by selector.
@MainActor
public struct AccessibilityElement {
    private let object: NSObject

    /// What kind of element it is, such as `AXButton`.
    public var role: String { value("accessibilityRole") as? String ?? "" }
    /// Its name.
    public var label: String { value("accessibilityLabel") as? String ?? "" }
    /// Its value as text, such as the text of a static text.
    public var text: String { value("accessibilityValue").map { "\($0)" } ?? "" }
    /// What it says for its value where that isn't the value itself, such as a slider's "None".
    public var valueDescription: String { value("accessibilityValueDescription") as? String ?? "" }
    /// Whether it can be used now.
    public var isEnabled: Bool { object.value(forKey: "accessibilityEnabled") as? Bool ?? false }
    /// Whether it is the chosen one of several.
    public var isSelected: Bool { object.value(forKey: "accessibilitySelected") as? Bool ?? false }
    /// Its place on the screen.
    public var frame: CGRect { (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .null }
    /// The names of its custom actions, such as Move Up.
    public var actionNames: Set<String> { Set(actions.map(\.name)) }

    /// Itself and everything below it.
    public var all: [AccessibilityElement] {
        let children = value("accessibilityChildren") as? [NSObject] ?? []
        return [self] + children.flatMap { AccessibilityElement(object: $0).all }
    }

    /// Everything below `view`. Nothing until SwiftUI is told an assistive app is there, which
    /// this does; the view must be in a window.
    public init(of view: NSView) {
        NSApplication.shared.perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        view.layoutSubtreeIfNeeded()
        self.init(object: view)
    }

    private init(object: NSObject) {
        self.object = object
    }

    /// The first element below with this role and, when given, this label.
    public func first(_ role: NSAccessibility.Role, label: String? = nil) -> AccessibilityElement? {
        all.first { $0.role == role.rawValue && (label == nil || $0.label == label) }
    }

    /// Runs the custom action called `name`. False when there is none.
    public func perform(_ name: String) -> Bool {
        actions.first { $0.name == name }?.handler?() ?? false
    }

    /// Clicks it, as VoiceOver does.
    public func press() {
        object.perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    /// Moves a slider one step up, as VoiceOver does.
    public func increment() {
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

    /// `rows` in a grouped form in a window, as Settings shows them, with VoiceOver's view of them
    /// ready. Keep the window while using its elements.
    public static func host(_ rows: some View) -> (window: NSWindow, root: AccessibilityElement) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: Form { rows }.formStyle(.grouped))
        window.contentView = view
        return (window, AccessibilityElement(of: view))
    }
}
