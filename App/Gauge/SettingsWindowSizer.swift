import AppKit
import GaugeCore
import SwiftUI

extension EnvironmentValues {
    /// Makes the Settings window as high as the page needs; nil outside of it.
    @Entry var settingsWindowSizer: SettingsWindowSizer?
}

/// Gives the Settings window the height of ``SettingsWindowHeight``.
///
/// The view inside it has no height of its own to give (`SettingsView` sets a least one), so nothing
/// SwiftUI does changes what is set here, and what a page needs doesn't depend on it either.
@MainActor
final class SettingsWindowSizer {
    /// What the sizer asks the Mac. Tests answer themselves.
    struct Mac {
        var reducesMotion: @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        /// Whether the user may be dragging the window.
        var isMouseDown: @MainActor () -> Bool = { NSEvent.pressedMouseButtons != 0 }
        /// The part of the window's screen that is free for windows.
        var room: @MainActor (NSWindow) -> CGRect = { ($0.screen ?? NSScreen.main)?.visibleFrame ?? .infinite }
    }

    private weak var window: NSWindow?
    private var rule = SettingsWindowHeight()
    /// The page that is open, with the height it needs below the toolbar.
    private var page: SettingsWindowHeight.Page?
    /// The name macOS saved the window's frame under, once this does it instead.
    private var savedName: NSWindow.FrameAutosaveName?
    private var isScheduled = false
    private var isResizing = false
    private var visibility: NSKeyValueObservation?
    private let center: NotificationCenter
    private let mac: Mac

    init(center: NotificationCenter = .default, mac: Mac = Mac()) {
        self.center = center
        self.mac = mac
    }

    /// Takes care of `window` from now on.
    func follow(_ window: NSWindow?) {
        center.removeObserver(self)
        visibility = nil
        self.window = window
        guard let window else { return }
        center.addObserver(self, selector: #selector(giveBack), name: NSWindow.willCloseNotification, object: window)
        center.addObserver(
            self, selector: #selector(giveBack), name: NSApplication.willTerminateNotification, object: nil)
        // By hand, by macOS, or with the window moved to another screen.
        for name in [
            NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
            NSWindow.didChangeScreenNotification,
        ] {
            center.addObserver(self, selector: #selector(schedule), name: name, object: window)
        }
        center.addObserver(
            self, selector: #selector(schedule), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // A closed window keeps its page, and opens with it again.
        visibility = window.observe(\.isVisible) { [weak self] window, _ in
            MainActor.assumeIsolated {
                if window.isVisible { self?.fit(isAnimated: false) }
            }
        }
        fit(isAnimated: false)
    }

    /// The page of `id` is open and needs `height` points below the toolbar.
    func open(_ id: FeatureID, needing height: CGFloat) {
        page = SettingsWindowHeight.Page(id: id, height: height)
        schedule()
    }

    /// The page of `id` is gone.
    func leave(_ id: FeatureID) {
        // The next page may have come first.
        guard page?.id == id else { return }
        page = nil
        schedule()
    }

    /// Waits until the page has settled: one comes and another goes in the same moment, and a
    /// window can't be resized while its views are being laid out.
    @objc private func schedule() {
        guard !isScheduled else { return }
        isScheduled = true
        MainRunLoop.perform { [weak self] in self?.settle() }
    }

    private func settle() {
        // Nothing says when a window is let go. Resizing it while it is dragged would tear it away.
        guard !mac.isMouseDown() else {
            Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.settle() }
            }
            return
        }
        isScheduled = false
        fit(isAnimated: !mac.reducesMotion())
    }

    private func fit(isAnimated: Bool) {
        // Resizing with an animation takes a moment, in which the page can change.
        guard !isResizing else { return schedule() }
        guard let window, window.isVisible, !window.inLiveResize else { return }
        resize(window, for: page, isAnimated: isAnimated)
    }

    @objc private func giveBack() {
        guard let window, !isResizing else { return }
        resize(window, for: nil, isAnimated: false)
    }

    private func resize(_ window: NSWindow, for page: SettingsWindowHeight.Page?, isAnimated: Bool) {
        let room = mac.room(window)
        var page = page
        page?.height += window.frame.height - window.contentLayoutRect.height
        let height = rule.height(for: page, now: window.frame.height, limit: room.height)
        if !rule.isUsersOwn { stopSaving(window) }
        if height != window.frame.height {
            isResizing = true
            window.setFrame(
                SettingsWindowHeight.frame(of: window.frame, height: height, on: room), display: true,
                animate: isAnimated)
            isResizing = false
        }
        if let savedName, rule.isUsersOwn { window.saveFrame(usingName: savedName) }
    }

    /// macOS saves the window's frame at every change, and a height given for a page would be there
    /// the next time as the user's own. So from the first of them on, the frame is saved here, while
    /// it is the user's. Giving the name back to the window instead would move it to the saved place,
    /// which with two displays can be on the other one.
    private func stopSaving(_ window: NSWindow) {
        guard !window.frameAutosaveName.isEmpty else { return }
        savedName = window.frameAutosaveName
        window.setFrameAutosaveName("")
    }
}
