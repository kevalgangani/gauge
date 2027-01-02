import CoreGraphics
import Foundation
import Testing
import os

/// Fails a test when the person at the Mac can see a window, popover or menu of the tests. For each suite that
/// opens any: `@Suite(.showsNothing)`.
///
/// It asks the window server, which knows best: AppKit makes some windows opaque by itself. Something that is there
/// for less than ``WindowWatch/interval`` can be missed. Suites run at the same time, macOS doesn't say which test
/// a window belongs to, and a closed one can still be there for a moment. So each test that runs then fails.
///
/// Runs that take pictures, with GAUGE_RENDER_DIR, show windows on purpose.
public struct ShowsNothing: SuiteTrait, TestTrait, TestScoping {
    /// Each test of the suite is watched by itself. Such a trait must be one of tests too, or the run crashes.
    public var isRecursive: Bool { true }

    public func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        InfoOfTheApp.applies
        guard ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"] == nil else { return try await function() }
        let watch = WindowWatch.shared.begin()
        defer {
            for window in WindowWatch.shared.end(watch) {
                Issue.record("This test, one before it or one that ran at the same time showed \(window)")
            }
        }
        try await function()
    }
}

extension Trait where Self == ShowsNothing {
    /// See ``ShowsNothing``.
    public static var showsNothing: Self { Self() }
}

/// A window of this process as the window server has it.
public struct WindowOnScreen: Equatable, Sendable, CustomStringConvertible {
    public let number: Int
    public let level: Int
    public let alpha: Double
    /// From the top left of the first screen.
    public let frame: CGRect

    public init(number: Int, level: Int, alpha: Double, frame: CGRect) {
        (self.number, self.level, self.alpha, self.frame) = (number, level, alpha, frame)
    }

    public var description: String { "window \(number) at level \(level), alpha \(alpha), \(frame)" }

    /// Whether somebody can see it on one of `screens`. The items in the menu bar don't count: they can't be hidden.
    public func isSeen(on screens: [CGRect]) -> Bool {
        guard alpha > 0 else { return false }
        // macOS says so of a window that is just opening or closing, and is seen. An item in the menu bar isn't.
        guard !frame.isEmpty else { return level != Self.menuBarLevel }
        return screens.contains { $0.intersects(frame) && !isMenuBarItem(on: $0) }
    }

    /// A dropdown and a notice are at the same level, but aren't in the bar.
    private func isMenuBarItem(on screen: CGRect) -> Bool {
        level == Self.menuBarLevel && frame.maxY <= screen.minY + Self.menuBarHeight
    }

    private static let menuBarLevel = Int(CGWindowLevelForKey(.statusWindow))
    /// As high as it gets, beside the camera of a MacBook.
    private static let menuBarHeight: CGFloat = 44
}

/// Looks at the windows of this process again and again, on a thread of its own: a menu keeps the main one.
final class WindowWatch: Sendable {
    static let shared = WindowWatch()
    /// The time between two looks.
    static let interval: TimeInterval = 0.01

    private struct State {
        /// What was seen during each watch that goes on, by the number of the window.
        var watches: [UUID: [Int: WindowOnScreen]] = [:]
        var isLooking = false
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    func begin() -> UUID {
        let id = UUID()
        let starts = state.withLock { state in
            state.watches[id] = [:]
            defer { state.isLooking = true }
            return !state.isLooking
        }
        if starts { Thread.detachNewThread { [self] in lookUntilDone() } }
        return id
    }

    /// Ends a watch, and says what was seen during it.
    func end(_ id: UUID) -> [WindowOnScreen] {
        look()
        let seen = state.withLock { $0.watches.removeValue(forKey: id) } ?? [:]
        return seen.values.sorted { $0.number < $1.number }
    }

    private func lookUntilDone() {
        while state.withLock({ state in
            state.isLooking = !state.watches.isEmpty
            return state.isLooking
        }) {
            autoreleasepool { look() }
            Thread.sleep(forTimeInterval: Self.interval)
        }
    }

    private func look() {
        let windows = Self.windows().filter { $0.alpha > 0 }
        guard !windows.isEmpty else { return }
        let screens = Self.screens()
        let seen = windows.filter { $0.isSeen(on: screens) }
        state.withLock { state in
            for id in state.watches.keys {
                for window in seen where state.watches[id]?[window.number] == nil {
                    state.watches[id]?[window.number] = window
                }
            }
        }
    }

    /// The windows of this process that are on screen, transparent ones too.
    private static func windows() -> [WindowOnScreen] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return all.compactMap { info in
            guard info[kCGWindowOwnerPID] as? Int32 == getpid(), let number = info[kCGWindowNumber] as? Int,
                let level = info[kCGWindowLayer] as? Int, let alpha = info[kCGWindowAlpha] as? Double
            else { return nil }
            let bounds = info[kCGWindowBounds] as? [String: CGFloat] ?? [:]
            let frame = CGRect(
                x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            return WindowOnScreen(number: number, level: level, alpha: alpha, frame: frame)
        }
    }

    private static func screens() -> [CGRect] {
        var (displays, count) = ([CGDirectDisplayID](repeating: 0, count: 16), UInt32(0))
        CGGetActiveDisplayList(16, &displays, &count)
        return displays.prefix(Int(count)).map(CGDisplayBounds)
    }
}
