import AppKit

/// Gauge as the host of its own unit tests. It then keeps out of the user's way: no Dock icon, never in
/// front, nothing of its own history or settings touched, and no item left in the menu bar at the end.
@MainActor
enum TestHost {
    /// Whether the unit tests run in this process.
    nonisolated static let isRunning = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// The controller whose items leave.
    static var controller: StatusBarController?

    /// Takes the items of `controller` out of the menu bar when the unit tests are over
    /// (``StatusBarController/leaveMenuBar()``).
    ///
    /// XCTest ends their host with `exit`, and that asks no app delegate. Its items were still in the menu
    /// bar then, so every few runs macOS started another copy of Gauge: whichever Debug build it found, with
    /// that build's settings, and it stayed.
    static func leavesMenuBar(of controller: StatusBarController) {
        self.controller = controller
        atexit {
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated { TestHost.controller?.leaveMenuBar() }
            // Also for the items of the last tests, which are gone but not yet from the menu bar.
            RunLoop.main.run(until: .now + 0.1)
        }
    }
}
