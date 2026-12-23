import AppKit
import SwiftUI
import Testing

/// One element VoiceOver finds in a view.
@MainActor
struct AccessibleElement {
    let role: String
    let label: String?
    let value: String?
    /// The names of its extra actions, such as "Show in Finder".
    let actions: [String]
    let object: NSObject

    var isButton: Bool { role == NSAccessibility.Role.button.rawValue }

    /// What VoiceOver reads: the label, then the value.
    var spoken: String { [label, value].compactMap(\.self).joined(separator: ", ") }

    /// Where it is on the screen, which for a button is where it reacts.
    var frame: CGRect { (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .null }

    /// Clicks it, as VoiceOver does.
    func press() { _ = object.perform(NSSelectorFromString("accessibilityPerformPress")) }
}

/// Hosts a view in a window that never shows, to read what VoiceOver would and press its buttons.
@MainActor
final class AccessibilityTree {
    private let window: NSWindow
    let host: NSView

    init(_ view: some View, width: CGFloat = 320, isDark: Bool = false) {
        // SwiftUI builds the tree only once something asks for it, as VoiceOver does with this. The
        // method is deprecated but the only one that takes the attribute, so it is called by name.
        NSApplication.shared.perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        let host = NSHostingView(rootView: view.frame(width: width))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.contentView = host
        self.host = host
    }

    /// Every element, in reading order, once pending updates are done.
    func elements() async throws -> [AccessibleElement] {
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        host.layoutSubtreeIfNeeded()
        return Array(Self.elements(in: host).dropFirst())
    }

    /// The first element whose label starts with `label`.
    func element(_ label: String) async throws -> AccessibleElement? {
        try await elements().first { $0.label?.hasPrefix(label) == true }
    }

    /// Gives the view the height it asks for now, as the popover does.
    func resizeToFit() async throws {
        for _ in 0..<2 {
            try await Task.sleep(for: .milliseconds(50))
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
        }
        try await Task.sleep(for: .milliseconds(350))
    }

    /// A PNG of the view as it is once pending updates are done.
    func picture() async throws -> Data {
        _ = try await elements()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        return try #require(image.representation(using: .png, properties: [:]))
    }

    /// The scroll view in use; nil when everything fits.
    var scrollView: NSScrollView? {
        func find(_ view: NSView) -> NSScrollView? {
            view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first
        }
        return find(host)
    }

    private static func elements(in object: NSObject) -> [AccessibleElement] {
        let actions = read("accessibilityCustomActions", of: object) as? [NSAccessibilityCustomAction] ?? []
        // Elements that aren't controls carry their value as a description.
        let value = read("accessibilityValue", of: object) ?? read("accessibilityValueDescription", of: object)
        let element = AccessibleElement(
            role: read("accessibilityRole", of: object) as? String ?? "",
            // A menu button's name is its title.
            label: read("accessibilityLabel", of: object) as? String
                ?? (read("accessibilityTitle", of: object) as? NSAttributedString)?.string,
            value: value as? String,
            actions: actions.map(\.name), object: object)
        let children = read("accessibilityChildren", of: object) as? [NSObject] ?? []
        return [element] + children.flatMap(elements(in:))
    }

    /// SwiftUI's elements answer the methods without declaring the protocol.
    private static func read(_ name: String, of object: NSObject) -> Any? {
        let selector = NSSelectorFromString(name)
        return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
    }
}
