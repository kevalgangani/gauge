import AppKit

/// The popover of a dropdown, which knows when it is closing.
///
/// `isShown` stays true until the animation has ended, half a second after the close began, and
/// showing the popover does nothing until then.
final class DropdownPopover: NSPopover {
    /// Whether it is on its way out.
    private(set) var isClosing = false
    /// Whether it is on screen to stay.
    var isOpen: Bool { isShown && !isClosing }

    override init() {
        super.init()
        behavior = .transient
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(closeBegan), name: NSPopover.willCloseNotification, object: self)
        center.addObserver(
            self, selector: #selector(closeEnded), name: NSPopover.didCloseNotification, object: self)
        if TestHost.isRunning {
            center.addObserver(
                self, selector: #selector(hideFromSight), name: NSPopover.willShowNotification, object: self)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func closeBegan() { isClosing = true }
    @objc private func closeEnded() { isClosing = false }

    /// Nobody is to see a dropdown of a test. It has its window by now, which isn't on screen yet.
    @objc private func hideFromSight() { contentViewController?.view.window?.alphaValue = 0 }
}
