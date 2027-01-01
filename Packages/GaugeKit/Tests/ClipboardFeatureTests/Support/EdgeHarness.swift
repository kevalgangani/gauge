import AppKit
import GaugeTestSupport
import Observation
import Testing

@testable import ClipboardFeature

/// The watcher of the screen's edge, with a made-up pointer, time, Dock and screen.
@MainActor
final class EdgeHarness {
    /// Stands for the panel, which tells when it opens and closes.
    @MainActor
    @Observable
    final class Panel {
        var isOpen = false
        @ObservationIgnored var openings = 0
    }

    static let screen = EdgeDesktop.Screen(
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: CGRect(x: 0, y: 0, width: 1440, height: 870))

    let settings = ClipboardSettings(defaults: TestDefaults().defaults)
    let panel = Panel()
    let center = NotificationCenter()
    var screens = [screen]
    var dock = EdgeDesktop.Dock()
    var tiles: DockTiles?
    /// How often it was asked what stands in the Dock.
    private(set) var tileReadings = 0
    var isButtonHeld = false { didSet { lastButton = uptime } }
    private var lastButton: TimeInterval = 0
    /// What macOS says of the lock, if it does.
    var isLocked: Bool?
    let workspace = NotificationCenter()
    let locks = NotificationCenter()
    private(set) var pointer = CGPoint(x: 500, y: 500)
    private(set) var uptime: TimeInterval = 100
    /// How often the monitors were added.
    private(set) var startings = 0
    /// Runs when the pointer moves; nil while nobody watches it.
    private(set) var onMove: (@MainActor () -> Void)?
    private var onDockChange: (@MainActor () -> Void)?
    /// A wait that hasn't ended. `task`: what waits, unless it was given up before.
    private struct Sleeper {
        let end: TimeInterval
        let task: Task<Void, Never>?
        let continuation: CheckedContinuation<Void, Never>
    }

    private var sleepers: [Sleeper] = []

    var isWatched: Bool { onMove != nil }
    /// How many waits there are, also those that were given up.
    var waits: Int { sleepers.count }

    private(set) lazy var watcher = EdgeWatcher(
        settings: settings, desktop: desktop, isOpen: { [panel] in panel.isOpen },
        open: { [panel] in
            panel.openings += 1
            panel.isOpen = true
        })

    var desktop: EdgeDesktop {
        EdgeDesktop(
            screens: { self.screens }, pointer: { self.pointer }, isButtonHeld: { self.isButtonHeld },
            dock: { self.dock },
            dockTiles: {
                self.tileReadings += 1
                return self.tiles
            }, sinceButton: { self.uptime - self.lastButton }, uptime: { self.uptime },
            sleep: { duration in
                let end = self.uptime + duration / .seconds(1)
                let task = Task.isCancelled ? nil : self.watcher.waiting
                await withCheckedContinuation {
                    self.sleepers.append(Sleeper(end: end, task: task, continuation: $0))
                }
            },
            watchMoves: { action in
                self.startings += 1
                self.onMove = action
                return { self.onMove = nil }
            },
            watchDock: { action in
                self.onDockChange = action
                return self.center
            }, isLocked: { self.isLocked }, center: center, workspace: workspace, locks: locks)
    }

    /// Runs `body` with a watcher that is on, and ends its waits.
    static func run(isOn: Bool = true, _ body: @MainActor (EdgeHarness) async -> Void) async {
        let harness = EdgeHarness()
        harness.settings.isEnabled = isOn
        harness.settings.opensAtEdge = isOn
        harness.watcher.apply()
        await body(harness)
        harness.end()
    }

    private func end() {
        settings.isEnabled = false
        watcher.apply()
        for sleeper in sleepers { sleeper.continuation.resume() }
        sleepers = []
    }

    /// Moves the pointer as macOS tells of it.
    func move(_ x: CGFloat, _ y: CGFloat) async {
        pointer = CGPoint(x: x, y: y)
        onMove?()
        await settle()
    }

    /// Moves it without telling, as during a drag.
    func moveUnseen(_ x: CGFloat, _ y: CGFloat) { pointer = CGPoint(x: x, y: y) }

    /// Lets time pass with the pointer still.
    func pass(_ seconds: TimeInterval) async {
        // Sums of fractions are a hair off.
        uptime += seconds + 0.000_1
        let due = sleepers.filter { $0.end <= uptime }
        sleepers.removeAll { $0.end <= uptime }
        for sleeper in due { sleeper.continuation.resume() }
        await settle()
    }

    func changeDock(_ dock: EdgeDesktop.Dock) {
        self.dock = dock
        onDockChange?()
    }

    /// Waits until the watcher has dealt with all that it was told. When a wait ends, it goes on by way of Swift's
    /// threads, and those can take any time.
    func settle() async {
        // A change of the setting or the panel comes to it in the next turn of the main actor.
        await Task { @MainActor in }.value
        let isQuiet = await waitUntil { [self] in
            guard let waiting = watcher.waiting else { return true }
            return sleepers.contains { $0.task == waiting }
        }
        #expect(isQuiet)
        // It may have opened the panel.
        await Task { @MainActor in }.value
    }
}
