import AppKit
import GaugeUI

/// What Clipboard asks the Mac. Tests answer themselves.
@MainActor
struct Mac {
    /// Whether Gauge may read what is copied. Asking reads nothing.
    var access: () -> PasteboardAccess
    /// A number that changes with each copy. Asking for it reads nothing.
    var changeCount: () -> Int
    /// Reads what is on the clipboard and was copied while this app was in front.
    var read: (ClipSource, IgnoreRules) -> ClipReader.Result
    /// Reads one form of what is on the clipboard, so that macOS asks, and says whether it got anything. See
    /// ``ClipReader/readOneForm(of:front:rules:)``.
    var readOneForm: (ClipSource, IgnoreRules) -> Bool
    /// Where it is from by its marks alone; nil when it mustn't be saved. See ``ClipReader/source(on:front:rules:)``.
    var source: (ClipSource, IgnoreRules) -> ClipSource?
    /// The app in front.
    var frontApp: () -> ClipSource
    /// Opens the list of apps that may read what others copy.
    var openPasteboardSettings: () -> Void
    /// The sound for something that was saved.
    var playSound: () -> Void
    /// Waits this long.
    var wait: (Duration) async -> Void
    /// Runs an action every so many seconds, at most the second number of them late, until what it returns is called.
    var every: (TimeInterval, TimeInterval, @escaping @MainActor () -> Void) -> @MainActor () -> Void

    /// This Mac with its real clipboard.
    static var live: Mac { Mac(board: .general) }
}

extension Mac {
    /// This Mac with `board` as its clipboard.
    init(board: NSPasteboard) {
        self.init(
            access: { PasteboardAccess(to: board) },
            changeCount: { board.changeCount },
            read: { ClipReader().read(board, front: $0, rules: $1) },
            readOneForm: { ClipReader().readOneForm(of: board, front: $0, rules: $1) },
            source: { ClipReader().source(on: board, front: $0, rules: $1) },
            frontApp: {
                let app = NSWorkspace.shared.frontmostApplication
                return ClipSource(bundleID: app?.bundleIdentifier, name: app?.localizedName)
            },
            openPasteboardSettings: { SystemSettingsPage.pasteboard.open() },
            playSound: {
                // not a text: one of macOS's sounds
                NSSound(named: "Pop")?.play()
            },
            wait: { try? await Task.sleep(for: $0) },
            every: { interval, tolerance, action in
                let timer = Timer(timeInterval: interval, repeats: true) { _ in
                    MainActor.assumeIsolated(action)
                }
                timer.tolerance = tolerance
                // Also while a menu is open or something is dragged.
                RunLoop.main.add(timer, forMode: .common)
                return { timer.invalidate() }
            })
    }
}
