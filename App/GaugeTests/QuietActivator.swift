import AppKit

@testable import Gauge

/// Opens dropdowns without activating the test host or moving focus.
@MainActor
final class QuietActivator: DropdownActivating {
    /// The app that had the focus before, until it gets it back.
    var previous: pid_t?
    func activateApp() {}
    func makeKey(_ window: NSWindow?) {}
    func returnFocus() -> pid_t? {
        defer { previous = nil }
        return previous
    }
}
