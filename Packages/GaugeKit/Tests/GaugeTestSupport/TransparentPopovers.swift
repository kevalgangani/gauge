import AppKit

/// Makes each popover that opens transparent, before it is on screen, until ``stop()``.
@MainActor
public final class TransparentPopovers {
    private let observer: any NSObjectProtocol

    /// Starts with the next popover, whoever opens it.
    public init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSPopover.willShowNotification, object: nil, queue: nil
        ) { notification in
            let popover = notification.object as? NSPopover
            // It has its window by now.
            MainActor.assumeIsolated { popover?.contentViewController?.view.window?.alphaValue = 0 }
        }
    }

    /// Leaves the popovers that open from now on as they are.
    public func stop() { NotificationCenter.default.removeObserver(observer) }
}
