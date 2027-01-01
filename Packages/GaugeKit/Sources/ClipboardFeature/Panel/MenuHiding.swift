import AppKit

/// Keeps the menus of the panel out of what others see of the screen, as they have the names of collections.
///
/// macOS doesn't say which window a menu is in, and uses it again for Gauge's other menus. So the windows before and
/// after it opened are compared, and each gets back what it had.
@MainActor
final class MenuHiding {
    /// The windows on the screen as high as a menu.
    private let windows: () -> [NSWindow]
    /// Those that were there before a menu opened.
    private var before = NSHashTable<NSWindow>.weakObjects()
    /// The windows of menus, with what they had.
    private var hidden: [(window: NSWindow, sharing: NSWindow.SharingType)] = []
    /// Another number each time a menu opens or closes.
    private var turn = 0

    init(_ windows: @escaping () -> [NSWindow]) { self.windows = windows }

    /// Remembers the windows that aren't of a menu. To be called before one can open.
    func lookBefore() {
        before.removeAllObjects()
        for window in windows() { before.add(window) }
    }

    /// Hides the menu that opens now.
    func menuOpened() {
        turn += 1
        hideNew()
        // Its window may come only now.
        RunLoop.main.perform(inModes: [.eventTracking]) { [weak self, turn] in
            MainActor.assumeIsolated { if self?.turn == turn { self?.hideNew() } }
        }
    }

    private func hideNew() {
        // One that still fades is known from the menu before.
        for window in windows() where !before.contains(window) && !hidden.contains(where: { $0.window === window }) {
            hidden.append((window, window.sharingType))
            window.sharingType = .none
        }
    }

    /// Gives the windows back as they were once the menu has faded, unless another one is open by then.
    func menuClosed(_ sleep: @escaping (Duration) async -> Void) {
        guard !hidden.isEmpty else { return }
        turn += 1
        Task { [turn] in
            await sleep(.seconds(2))
            guard turn == self.turn else { return }
            for (window, sharing) in hidden { window.sharingType = sharing }
            hidden = []
        }
    }
}
