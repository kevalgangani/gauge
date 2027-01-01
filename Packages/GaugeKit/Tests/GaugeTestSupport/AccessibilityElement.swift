import AppKit
import SwiftUI

/// One element of what a view offers to VoiceOver, for tests that check it.
///
/// SwiftUI's elements answer AppKit's accessibility messages without conforming to its protocol in
/// Swift, so they are read by selector.
///
/// Every message is sent only to an element that has it. One that hasn't raises an Objective-C
/// exception, and AppKit catches that further out, past the test: Swift then never hears that the
/// test's job has ended, and the whole run crashes a moment later, in whatever code comes next.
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
    /// as a description. A segmented control's is the name of its chosen segment.
    public var text: String {
        guard let value = value("accessibilityValue") ?? value("accessibilityValueDescription") else { return "" }
        // An element of its own, made anew at each look.
        let groups = [NSAccessibility.Role.radioGroup.rawValue, NSAccessibility.Role.tabGroup.rawValue]
        if groups.contains(role), let segment = value as? NSObject {
            return AccessibilityElement(object: segment).label
        }
        return "\(value)"
    }
    /// What VoiceOver reads: the label, then the value.
    public var spoken: String { [label, text].filter { !$0.isEmpty }.joined(separator: ", ") }
    /// What it says for its value where that isn't the value itself, such as a slider's "None".
    public var valueDescription: String { value("accessibilityValueDescription") as? String ?? "" }
    /// Whether it can be used now.
    public var isEnabled: Bool { scalar("accessibilityEnabled") as? Bool ?? false }
    /// Whether it is the chosen one of several.
    public var isSelected: Bool { scalar("accessibilitySelected") as? Bool ?? false }
    /// Whether it is the chosen segment of a segmented control, which says so by its value.
    public var isChosenSegment: Bool { role == NSAccessibility.Role.radioButton.rawValue && text == "1" }
    /// What it is for, as help and hints say.
    public var help: String { value("accessibilityHelp") as? String ?? "" }
    /// Whether it can be pressed, as VoiceOver offers it.
    public var canBePressed: Bool { canPerform("accessibilityPerformPress") }
    /// Its place on the screen.
    public var frame: CGRect { (scalar("accessibilityFrame") as? NSValue)?.rectValue ?? .null }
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

    /// Clicks it, as VoiceOver does, and waits until `tookEffect` holds, at most ten seconds. Does
    /// nothing with an element that can't be pressed.
    ///
    /// The suite needs ``SurvivesRunLoopStops``, except in the app's own tests: AppKit's controls stop
    /// the run loop, see ``inOwnRunLoop(_:until:)``.
    public func press(until tookEffect: () -> Bool = { true }) {
        guard canBePressed else { return }
        inOwnRunLoop({ object.perform(NSSelectorFromString("accessibilityPerformPress")) }, until: tookEffect)
    }

    /// Moves a slider one step up, as VoiceOver does.
    public func increment() {
        guard canPerform("accessibilityPerformIncrement") else { return }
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

    /// A value that isn't an object, such as a frame or a switch's state.
    private func scalar(_ key: String) -> Any? {
        let getters = [key, "is" + key.prefix(1).uppercased() + key.dropFirst()]
        guard getters.contains(where: { object.responds(to: NSSelectorFromString($0)) }) else { return nil }
        return object.value(forKey: key)
    }

    /// Whether the element allows `name`, one of AppKit's `accessibilityPerform…` messages, and can
    /// carry it out.
    private func canPerform(_ name: String) -> Bool {
        typealias IsAllowed = @convention(c) (NSObject, Selector, Selector) -> Bool
        let action = NSSelectorFromString(name)
        let question = NSSelectorFromString("isAccessibilitySelectorAllowed:")
        guard object.responds(to: action), object.responds(to: question),
            unsafeBitCast(object.method(for: question), to: IsAllowed.self)(object, question, action)
        else { return false }
        // SwiftUI's links say they can be pressed, but leave it to AppKit's own method, which passes
        // it on to one that they don't have.
        let isInherited =
            object is NSAccessibilityElement
            && object.method(for: action) == NSAccessibilityElement.instanceMethod(for: action)
        return !isInherited || object.responds(to: NSSelectorFromString("accessibilityPerformAction:"))
    }

    /// `rows` in a grouped form in a window, as Settings shows them, with VoiceOver's view of them
    /// ready. Keep the window while using its elements.
    public static func host(_ rows: some View) -> (window: NSWindow, root: AccessibilityElement) {
        let form = HostedView(form: rows)
        return (form.window, form.root)
    }
}
