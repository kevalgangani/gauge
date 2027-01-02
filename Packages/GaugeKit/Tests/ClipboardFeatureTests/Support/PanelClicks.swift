import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Real presses of the mouse button in the panel, sent the way macOS sends them.
extension WindowHarness {
    /// Runs `body` with the panel open, transparent and beside all screens, where nobody sees it. There it takes clicks
    /// as it does when it has the keyboard.
    ///
    /// Suites run at the same time, and what this changes is there once for all windows. So they take turns.
    func whileClickable(_ body: @MainActor (ClipPanel) async throws -> Void) async throws {
        try await Self.inTurn { try await beClickable(body) }
    }

    /// Runs `body` while no other test has a window to click in.
    static func inTurn(_ body: () async throws -> Void) async throws {
        while isClickable { try await Task.sleep(for: .milliseconds(5)) }
        isClickable = true
        defer { isClickable = false }
        try await body()
    }

    private func beClickable(_ body: @MainActor (ClipPanel) async throws -> Void) async throws {
        let panel = try panel
        let isKey = #selector(getter: NSWindow.isKeyWindow)
        let method = try #require(class_getInstanceMethod(NSWindow.self, isKey))
        let real = method_getImplementation(method)
        let ask = unsafeBitCast(real, to: (@convention(c) (NSWindow, Selector) -> Bool).self)
        // Only this window says so. Tests never take the keyboard from whoever uses the Mac.
        let answer: @convention(block) (NSWindow) -> Bool = { [weak panel] in $0 === panel || ask($0, isKey) }
        method_setImplementation(method, imp_implementationWithBlock(answer))
        panel.alphaValue = 0
        panel.setFrameOrigin(CGPoint(x: -6_000, y: 200))
        panel.orderFrontRegardless()
        defer {
            panel.orderOut(nil)
            method_setImplementation(method, real)
        }
        _ = try await HostedView.elements(in: try #require(panel.contentView)) { !$0.isEmpty }
        try await ActiveApp.pretending { try await body(panel) }
    }

    /// Presses and releases the button at `point` of `view`. `keys` are held for the press, and no longer for the
    /// release.
    func click(
        _ point: CGPoint, of view: NSView, in panel: ClipPanel, holding keys: NSEvent.ModifierFlags = []
    ) throws {
        let place = view.convert(point, to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: place, modifierFlags: type == .leftMouseDown ? keys : [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        // A control that follows the mouse by itself doesn't return before it finds the release in the queue.
        NSApplication.shared.postEvent(try event(.leftMouseUp), atStart: false)
        panel.sendEvent(try event(.leftMouseDown))
        while let release = NSApplication.shared.nextEvent(
            matching: .leftMouseUp, until: nil, inMode: .default, dequeue: true)
        {
            panel.sendEvent(release)
        }
    }
}

/// Lets controls take the focus as with Keyboard Navigation on, for as long as `body` runs. Nothing else can run
/// meanwhile.
@MainActor
func withKeyboardNavigation<Result>(_ body: () throws -> Result) throws -> Result {
    let isOn = #selector(getter: NSApplication.isFullKeyboardAccessEnabled)
    let method = try #require(class_getInstanceMethod(NSApplication.self, isOn))
    let yes: @convention(block) (NSApplication) -> Bool = { _ in true }
    let real = method_setImplementation(method, imp_implementationWithBlock(yes))
    defer { method_setImplementation(method, real) }
    return try body()
}

extension NSView {
    /// The first view of a type in this one, of those that `isIt` holds for.
    func first<Found: NSView>(_ type: Found.Type, where isIt: (Found) -> Bool = { _ in true }) -> Found? {
        if let found = self as? Found, isIt(found) { return found }
        for view in subviews { if let found = view.first(type, where: isIt) { return found } }
        return nil
    }
}

extension NSSegmentedControl {
    /// The middle of a segment.
    func middle(of segment: Int) -> CGPoint {
        let widths = (0..<segmentCount).map { width(forSegment: $0) }
        // The control adds a little between them.
        let scale = bounds.width / widths.reduce(0, +)
        return CGPoint(x: (widths[..<segment].reduce(0, +) + widths[segment] / 2) * scale, y: bounds.midY)
    }
}

/// In place of the menu, which would show on the screen.
final class SilentCell: NSPopUpButtonCell {
    private(set) var openings = 0
    /// Whether the button took the focus during a click on it; nil when macOS opened the menu without asking the cell.
    private(set) var tookFocus: Bool?

    override func performClick(withFrame frame: NSRect, in view: NSView) { openings += 1 }
    override func trackMouse(with event: NSEvent, in rect: NSRect, of view: NSView, untilMouseUp: Bool) -> Bool {
        openings += 1
        tookFocus = view.acceptsFirstResponder
        return true
    }
}
