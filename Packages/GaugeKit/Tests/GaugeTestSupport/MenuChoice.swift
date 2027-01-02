import AppKit
import ObjectiveC
import Testing

extension AccessibilityElement {
    /// Opens the menu of this pop-up button and chooses the item called `title`, then waits as
    /// ``press(until:)`` does. Nobody sees the menu.
    public func choose(_ title: String, until tookEffect: () -> Bool) {
        // The menu is there only while it is open.
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated { (note.object as? NSMenu)?.chooseOnceUp(title) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        NSWindow.whileTransparent { press(until: tookEffect) }
    }
}

extension NSWindow {
    /// Runs `body`, such as a click that opens a menu and returns once it has closed, and keeps the menu transparent.
    ///
    /// AppKit makes the window of a menu, and then makes it opaque, right before it shows it: there is no moment
    /// in between to hide it. So this changes every window of the process: whichever is given an opacity
    /// meanwhile, by another test too, becomes transparent and stays so.
    public static func whileTransparent(_ body: () -> Void) {
        typealias Setter = @convention(c) (NSWindow, Selector, CGFloat) -> Void
        let selector = #selector(setter: NSWindow.alphaValue)
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else {
            Issue.record("The menu would be seen")
            return
        }
        let original = method_getImplementation(method)
        let setAlpha = unsafeBitCast(original, to: Setter.self)
        let hide: @convention(block) (NSWindow, CGFloat) -> Void = { window, _ in setAlpha(window, selector, 0) }
        let replacement = imp_implementationWithBlock(hide)
        method_setImplementation(method, replacement)
        defer {
            method_setImplementation(method, original)
            imp_removeBlock(replacement)
        }
        OneMenuAtATime.run(body)
    }
}

/// macOS has one menu open at a time, of all apps: one that opens closes the others. Tests run in several processes
/// at once, so they take turns. Whoever ends, or crashes, gives its turn back.
@MainActor private enum OneMenuAtATime {
    private static let file = open(
        NSTemporaryDirectory() + "gauge-tests-menu.lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    /// A menu has a run loop, in which another test of this process can open one.
    private static var depth = 0

    static func run(_ body: () -> Void) {
        if depth == 0 { flock(file, LOCK_EX) }
        depth += 1
        defer {
            depth -= 1
            if depth == 0 { flock(file, LOCK_UN) }
        }
        body()
    }
}

extension NSMenu {
    /// A menu that has just begun tracking takes a choice only once it is up. Its tracking has a run loop
    /// of its own, hence the timer.
    fileprivate func chooseOnceUp(_ title: String) {
        nonisolated(unsafe) let menu = self
        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
            MainActor.assumeIsolated {
                menu.cancelTrackingWithoutAnimation()
                let index = menu.indexOfItem(withTitle: title)
                if index >= 0 { menu.performActionForItem(at: index) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}
