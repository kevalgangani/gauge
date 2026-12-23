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
    private weak var window: NSWindow?
    private var rule = SettingsWindowHeight()
    /// The page that is open, with the height it needs below the toolbar.
    private var page: SettingsWindowHeight.Page?
    private var isScheduled = false
    private var isResizing = false
    private var visibility: NSKeyValueObservation?
    private let center: NotificationCenter
    private let reducesMotion: () -> Bool

    /// Tests pass their own values: Reduce Motion is the Mac's, and only the app itself can say that
    /// it quits.
    init(
        center: NotificationCenter = .default,
        reducesMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    ) {
        self.center = center
        self.reducesMotion = reducesMotion
    }

    /// Takes care of `window` from now on.
    func follow(_ window: NSWindow?) {
        center.removeObserver(self)
        visibility = nil
        self.window = window
        guard let window else { return }
        // macOS saves the window's frame. What it was given for a page must not be taken for the
        // user's own height the next time.
        center.addObserver(self, selector: #selector(giveBack), name: NSWindow.willCloseNotification, object: window)
        center.addObserver(
            self, selector: #selector(giveBack), name: NSApplication.willTerminateNotification, object: nil)
        center.addObserver(
            self, selector: #selector(schedule), name: NSWindow.didEndLiveResizeNotification, object: window)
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
    ///
    /// Not with a `Task`: the animation runs a loop of its own, in which AppKit does whatever is due.
    /// If something there raises an exception, AppKit catches it outside of the task, Swift is left
    /// with the record of a task that is gone, and the app crashes at the next check of the actor.
    @objc private func schedule() {
        guard !isScheduled else { return }
        isScheduled = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isScheduled = false
                self.fit(isAnimated: !self.reducesMotion())
            }
        }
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
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite
        var page = page
        page?.height += window.frame.height - window.contentLayoutRect.height
        let height = rule.height(for: page, now: window.frame.height, limit: screen.height)
        guard height != window.frame.height else { return }
        isResizing = true
        window.setFrame(
            SettingsWindowHeight.frame(of: window.frame, height: height, on: screen), display: true,
            animate: isAnimated)
        isResizing = false
    }
}
