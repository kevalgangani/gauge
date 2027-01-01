import AppKit
import Testing

@testable import Gauge

/// Pins the order that opens a dropdown active in one click: activate Gauge, show the
/// popover, then make its window key.
@MainActor
struct DropdownActivationTests {
    @Test func activatesThenShowsThenMakesTheWindowKey() {
        let activator = RecordingActivator()
        let window = NSWindow()
        DropdownActivation.open(with: activator) {
            activator.steps.append("show")
        } window: {
            window
        }
        #expect(activator.steps == ["activate", "show", "makeKey"])
        #expect(activator.keyWindow === window)
    }

    @Test func asksForTheWindowOnlyAfterShowing() {
        let activator = RecordingActivator()
        DropdownActivation.open(with: activator) {
            activator.steps.append("show")
        } window: {
            activator.steps.append("window")
            return nil
        }
        #expect(activator.steps == ["activate", "show", "window", "makeKey"])
    }
}

@MainActor
private final class RecordingActivator: DropdownActivating {
    var steps: [String] = []
    private(set) var keyWindow: NSWindow?

    func activateApp() { steps.append("activate") }

    func makeKey(_ window: NSWindow?) {
        keyWindow = window
        steps.append("makeKey")
    }

    func returnFocus() -> pid_t? {
        steps.append("returnFocus")
        return nil
    }
}
