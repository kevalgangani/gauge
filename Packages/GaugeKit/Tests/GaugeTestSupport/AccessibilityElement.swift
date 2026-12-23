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
    /// Whether it can be clicked.
    public var isButton: Bool { role == NSAccessibility.Role.button.rawValue }
    /// Its name; a menu button's is its title.
    public var label: String {
        value("accessibilityLabel") as? String ?? (value("accessibilityTitle") as? NSAttributedString)?.string ?? ""
    }
    /// Its value as text, such as the text of a static text. Elements that aren't controls carry it
    /// as a description.
    public var text: String {
        (value("accessibilityValue") ?? value("accessibilityValueDescription")).map { "\($0)" } ?? ""
    }
    /// What VoiceOver reads: the label, then the value.
    public var spoken: String { [label, text].filter { !$0.isEmpty }.joined(separator: ", ") }
    /// What it says for its value where that isn't the value itself, such as a slider's "None".
    public var valueDescription: String { value("accessibilityValueDescription") as? String ?? "" }
    /// Whether it can be used now.
    public var isEnabled: Bool { object.value(forKey: "accessibilityEnabled") as? Bool ?? false }
    /// Whether it is the chosen one of several.
    public var isSelected: Bool { object.value(forKey: "accessibilitySelected") as? Bool ?? false }
    /// What it is for, as help and hints say.
    public var help: String { value("accessibilityHelp") as? String ?? "" }
    /// Whether it can be pressed, as VoiceOver offers it.
    public var canBePressed: Bool {
        typealias IsAllowed = @convention(c) (NSObject, Selector, Selector) -> Bool
        let question = NSSelectorFromString("isAccessibilitySelectorAllowed:")
        guard object.responds(to: question) else { return false }
        return unsafeBitCast(object.method(for: question), to: IsAllowed.self)(
            object, question, NSSelectorFromString("accessibilityPerformPress"))
    }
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

    /// Everything in `window`, its toolbar included; see ``init(of:)-(NSView)``.
    public init(of window: NSWindow) {
        if let view = window.contentView { _ = AccessibilityElement(of: view) }
        self.init(object: window)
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
    ///
    /// AppKit's switches and segmented controls stop the run loop they are pressed in. That would be
    /// the one the whole test run waits in, which then ends at once and reports success, so this
    /// presses them in a loop of its own.
    public func press() {
        nonisolated(unsafe) let object = object
        RunLoop.main.perform { _ = object.perform(NSSelectorFromString("accessibilityPerformPress")) }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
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
        let form = HostedView(form: rows)
        return (form.window, form.root)
    }
}
