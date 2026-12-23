import CoreGraphics
import Foundation

/// Windows and apps by last use, the latest first. Kept only while the switcher is on.
struct UseOrder: Equatable, Sendable {
    private(set) var windows: [CGWindowID] = []
    private(set) var apps: [pid_t] = []

    /// How many windows are remembered. Far more than anyone returns to, and it bounds what
    /// windows that close without a word leave behind.
    static let limit = 1000

    /// Records that `window` was used last.
    mutating func use(window: CGWindowID) {
        windows.removeAll { $0 == window }
        windows.insert(window, at: 0)
        if windows.count > Self.limit { windows.removeLast(windows.count - Self.limit) }
    }

    /// Records that the app `pid` was used last. Windows keep their order: an app can come
    /// forward without any of them being used.
    mutating func use(app pid: pid_t) {
        apps.removeAll { $0 == pid }
        apps.insert(pid, at: 0)
    }

    mutating func forget(window: CGWindowID) {
        windows.removeAll { $0 == window }
    }

    mutating func forget(app pid: pid_t) {
        apps.removeAll { $0 == pid }
    }
}
