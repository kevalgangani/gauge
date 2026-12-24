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
        /// How long a page's height has to stay the same before the window takes it, in seconds.
        var restTime: TimeInterval = 0.1
        /// How long the window waits for that at most, in seconds.
        var longestWait: TimeInterval = 0.5
        /// The time, in seconds from any moment on.
        var now: @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        /// Does something once, so many seconds from now.
        var timer: @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Timer = { delay, work in
            let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated(work) }
            RunLoop.main.add(timer, forMode: .common)
            return timer
        }
        /// Keeps a frame for the next launch as macOS does for a window with a name. macOS takes it from a
        /// window only, so one that never shows has it.
        var save: @MainActor (CGRect, NSWindow.FrameAutosaveName) -> Void = { frame, name in
            NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
                .saveFrame(usingName: name)
        }
        /// The part of the window's screen that is free for windows.
        var room: @MainActor (NSWindow) -> CGRect = { ($0.screen ?? NSScreen.main)?.visibleFrame ?? .infinite }
    }

    private weak var window: NSWindow?
    private var rule = SettingsWindowHeight()
    /// The page that is open, with the height it needs below the toolbar.
    private var page: SettingsWindowHeight.Page?
    /// The name macOS saved the window's frame under, once this does it instead.
    private var savedName: NSWindow.FrameAutosaveName?
    /// Until when a page that has just come may need less than it said.
    private var settledAt: TimeInterval = 0
    /// Runs while the page's height hasn't been at rest long enough, with when the wait began.
    private var rest: (timer: Timer, start: TimeInterval)?
    private var isScheduled = false
    /// Runs while the window is on its way to another height, with the frame it will have.
    private var change: (animation: FrameAnimation, end: CGRect)?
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
        change?.animation.stop()
        change = nil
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
                if window.isVisible { self?.fitUnlessWaiting() }
            }
        }
        fitUnlessWaiting()
    }

    /// The page of `id` is open and needs `height` points below the toolbar. The window goes there at once
    /// if that is known, and otherwise when the page has found its height.
    func open(_ id: FeatureID, needing height: CGFloat, isKnown: Bool = false) {
        if page?.id != id { settledAt = mac.now() + 1 }
        page = SettingsWindowHeight.Page(id: id, height: height)
        fit(atOnce: isKnown)
    }

    /// The page of `id` is gone. The window goes back at once if it is known that no other page with a
    /// height comes.
    func leave(_ id: FeatureID, isKnown: Bool = false) {
        // The next page may have come first.
        guard page?.id == id else { return }
        page = nil
        fit(atOnce: isKnown)
    }

    private func fit(atOnce: Bool) {
        guard atOnce else { return scheduleAtRest() }
        rest?.timer.invalidate()
        rest = nil
        schedule()
    }

    /// A page doesn't find its height at once: macOS first makes a form's switches a few points too
    /// high, for up to 60 ms. The window would grow for that and, as it never gets lower while the page
    /// is open, keep the room below it. So it waits until nothing has changed for a moment, too short to
    /// be seen as a pause. Going from one page to another is one movement this way too. A page that finds
    /// no rest gets the height it has by then.
    private func scheduleAtRest() {
        let now = mac.now()
        let start = rest?.start ?? now
        rest?.timer.invalidate()
        let timer = mac.timer(min(mac.restTime, max(0, start + mac.longestWait - now))) { [weak self] in
            self?.rest = nil
            self?.schedule()
        }
        rest = (timer, start)
    }

    /// For a window that comes on screen: at once, if its page has its height already.
    private func fitUnlessWaiting() {
        if rest == nil { fit(isAnimated: false) }
    }

    /// Not at once, because a window can't be resized while its views are being laid out.
    @objc private func schedule() {
        // The page comes with its own, and so does the end of a change.
        guard !isScheduled, rest == nil, change == nil else { return }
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
        guard change == nil, let window, window.isVisible, !window.inLiveResize else { return }
        resize(window, for: page, isAnimated: isAnimated)
    }

    @objc private func giveBack() {
        guard let window else { return }
        endChange()
        resize(window, for: nil, isAnimated: false)
    }

    private func resize(_ window: NSWindow, for page: SettingsWindowHeight.Page?, isAnimated: Bool) {
        let room = mac.room(window)
        var page = page
        page?.height += window.frame.height - window.contentLayoutRect.height
        page?.isSettling = mac.now() < settledAt
        let height = rule.height(for: page, now: window.frame.height, limit: room.height)
        if !rule.isUsersOwn { stopSaving(window) }
        if height != window.frame.height {
            let end = rule.frame(of: window.frame, height: height, on: room)
            if isAnimated { return change(window, to: end) }
            window.setFrame(end, display: true)
        }
        if let savedName, let frame = rule.frameToKeep(of: window.frame) { mac.save(frame, savedName) }
    }

    /// Takes the window to `end` in steps, between which the app goes on. With `animate`, AppKit would hold
    /// everything else until the window is there, and the mark in the tab bar would stop halfway.
    private func change(_ window: NSWindow, to end: CGRect) {
        let start = window.frame
        // AppKit's own time is felt as waiting for the page.
        let duration = min(window.animationResizeTime(end), 0.15)
        let animation = FrameAnimation(duration: duration) { [weak self, weak window] part in
            guard let self, let window, change != nil else { return }
            // A window someone takes hold of must not move under the pointer.
            guard part < 1, !mac.isMouseDown() else {
                endChange()
                return schedule()
            }
            window.setFrame(start.part(part, of: end), display: true)
        }
        animation.frameRate = Float(window.screen?.maximumFramesPerSecond ?? 60)
        change = (animation, end)
        animation.start()
    }

    /// Puts a window that is on its way where it goes.
    private func endChange() {
        guard let change else { return }
        change.animation.stop()
        window?.setFrame(change.end, display: true)
        self.change = nil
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

/// Says step by step how far a change has come, from 0 to 1, each on a turn of the main run loop of its own.
private final class FrameAnimation: NSAnimation {
    private let step: @MainActor (CGFloat) -> Void

    init(duration: TimeInterval, step: @escaping @MainActor (CGFloat) -> Void) {
        self.step = step
        super.init(duration: duration, animationCurve: .easeInOut)
        animationBlockingMode = .nonblocking
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var currentProgress: NSAnimation.Progress {
        didSet {
            let (step, part) = (step, currentProgress < 1 ? CGFloat(currentValue) : 1)
            MainActor.assumeIsolated { step(part) }
        }
    }
}

extension CGRect {
    /// The frame `part` of the way to `end`, with its top edge on whole points.
    fileprivate func part(_ part: CGFloat, of end: CGRect) -> CGRect {
        let top = (maxY + (end.maxY - maxY) * part).rounded()
        let height = (height + (end.height - height) * part).rounded()
        return CGRect(x: end.minX, y: top - height, width: end.width, height: height)
    }
}
