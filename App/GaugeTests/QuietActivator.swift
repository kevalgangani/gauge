import AppKit

@testable import Gauge

/// Opens dropdowns without activating the test host or moving focus.
@MainActor
final class QuietActivator: DropdownActivating {
    func activateApp() {}
    func makeKey(_ window: NSWindow?) {}
    func returnFocus() {}
}
