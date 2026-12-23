import AppKit

/// Empties the menu bar when the unit tests are over (``StatusBarController/leaveMenuBar()``).
///
/// XCTest ends their host, which is Gauge, with `exit`, and that asks no app delegate. Its items were
/// still in the menu bar then, so every few runs macOS started another copy of Gauge: whichever Debug
/// build it found, with that build's settings, and it stayed.
@MainActor
enum TestHostExit {
    /// The controller whose items leave.
    static var controller: StatusBarController?

    /// Takes the items of `controller` out of the menu bar when the process exits.
    static func leavesMenuBar(of controller: StatusBarController) {
        self.controller = controller
        atexit {
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated { TestHostExit.controller?.leaveMenuBar() }
            // Also for the items of the last tests, which are gone but not yet from the menu bar.
            RunLoop.main.run(until: .now + 0.1)
        }
    }
}
