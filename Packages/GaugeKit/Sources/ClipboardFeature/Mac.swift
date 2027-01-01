import AppKit
import Carbon.HIToolbox
import GaugeCore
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
    /// The same without holding up the main thread: an app may take its time to give what was copied. Nil for a Mac
    /// that reads at once.
    var readAside: ((ClipSource, IgnoreRules) async -> ClipReader.Result)?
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
    /// The time, as a clock has it that never jumps.
    var now: () -> ContinuousClock.Instant = { .now }
    /// Waits this long.
    var sleep: (Duration) async -> Void
    /// Runs an action every so many seconds, at most the second number of them late, until what it returns is called.
    var every: (TimeInterval, TimeInterval, @escaping @MainActor () -> Void) -> @MainActor () -> Void
    /// Puts forms and files on the clipboard, in place of what is there. Returns the ``changeCount`` of that, or nil
    /// when the clipboard didn't take them.
    var write: ([ClipForm], [URL]) -> Int?
    /// The process of the app in front.
    var frontPID: () -> pid_t?
    /// Whether Gauge may press keys in other apps.
    var hasAccessibility: () -> Bool
    /// Whether a password field, or an app that protects typing like one, keeps keys from other apps.
    var hasSecureInput: () -> Bool
    /// Whether a window of Gauge has the keyboard. Its panel can while another app is in front.
    var hasKeyWindow: () -> Bool
    /// Whether the user holds Command, Shift, Option or Control.
    var modifiersAreDown: () -> Bool
    /// Presses ⌘V, and says whether it could.
    var pressPaste: () -> Bool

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
            readAside: { [name = board.name] in await Self.read(name, front: $0, rules: $1) },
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
            sleep: { try? await Task.sleep(for: $0) },
            every: { interval, tolerance, action in
                let timer = Timer(timeInterval: interval, repeats: true) { _ in
                    MainActor.assumeIsolated(action)
                }
                timer.tolerance = tolerance
                // Also while a menu is open or something is dragged.
                RunLoop.main.add(timer, forMode: .common)
                return { timer.invalidate() }
            },
            write: { Self.write($0, $1, to: board) },
            frontPID: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            hasAccessibility: { AXIsProcessTrusted() },
            hasSecureInput: { IsSecureEventInputEnabled() },
            // The app's own keyWindow isn't meant for an app that isn't active.
            hasKeyWindow: { NSApplication.shared.windows.contains(where: \.isKeyWindow) },
            modifiersAreDown: { KeyPresser.modifiersAreDown() },
            pressPaste: { KeyPresser.pressPaste() })
    }

    /// Reads while something else may be written there, and then gets no more. Each has a thread of its own, as an app
    /// that doesn't answer would hold up the next.
    private static func read(
        _ name: NSPasteboard.Name, front: ClipSource, rules: IgnoreRules
    ) async -> ClipReader.Result {
        await withCheckedContinuation { continuation in
            reading.async {
                let result = ClipReader().read(NSPasteboard(name: name), front: front, rules: rules)
                continuation.resume(returning: result)
            }
        }
    }

    private static let reading = DispatchQueue(
        label: "\(Log.subsystem).clipboard.reading", qos: .userInitiated, attributes: .concurrent)

    /// Puts each of `urls` on `board` as an item, and `forms` in the first.
    private static func write(_ forms: [ClipForm], _ urls: [URL], to board: NSPasteboard) -> Int? {
        let items =
            urls.isEmpty
            ? [NSPasteboardItem()]
            : urls.map { url in
                let item = NSPasteboardItem()
                item.setString(url.absoluteString, forType: .fileURL)
                return item
            }
        for form in forms { items.first?.setData(form.data, forType: NSPasteboard.PasteboardType(form.type)) }
        let count = board.clearContents()
        // It fails when another app took the clipboard just now.
        return board.writeObjects(items) ? count : nil
    }
}
