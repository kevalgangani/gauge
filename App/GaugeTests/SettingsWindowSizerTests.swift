import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import Gauge

/// Pins that the Settings window grows for a long dropdown and gets its own height back, with the
/// app's own window and with a plain one.
@MainActor
@Suite(.showsNothing, .serialized)
struct SettingsWindowSizerTests {
    /// What is free below the longer column: the same as above the preview, up to a whole point, and
    /// up to one more when a reading takes a little less room than the one the window grew for.
    private let margin: ClosedRange<CGFloat> = 20...22

    /// Whichever of its columns is the longer one; see `DropdownTabHeightTests` for one that changes.
    @Test func theWindowIsAsHighAsADropdownNeeds() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let cpu = try #require(model.modules.first { $0.id == "cpu" })
        let customization = try #require(cpu.feature.dropdownCustomization)
        let (before, order) = (model.destination, customization.sectionStates)
        defer {
            model.destination = before
            for section in order { customization.setShown(section.isShown, sectionID: section.id) }
        }
        model.destination = .general
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        let usual = window.frame
        let limit = try #require(window.screen ?? .main).visibleFrame.height
        let saved = { UserDefaults.standard.string(forKey: "NSWindow Frame com_apple_SwiftUI_Settings_window") }
        let own = saved()

        for section in order { customization.setShown(true, sectionID: section.id) }
        model.destination = .module("cpu", .dropdown)
        #expect(await waitUntil { fits(window, limit: limit) })
        #expect(window.frame.height >= usual.height)
        #expect(window.frame.height == limit || window.frame.maxY == usual.maxY)

        // What macOS keeps for the next launch stays the user's own, also when the window is moved.
        let grown = window.frame
        window.setFrameOrigin(CGPoint(x: grown.minX + 10, y: grown.minY))
        try await Task.sleep(for: .milliseconds(100))
        #expect(saved() == own)
        window.setFrameOrigin(grown.origin)

        // With nothing in the dropdown the window stays as it is until the tab is left.
        for section in order { customization.setShown(false, sectionID: section.id) }
        try await Task.sleep(for: .seconds(0.5))
        #expect(window.frame == grown)
        model.destination = .general
        #expect(await waitUntil { window.frame.size == usual.size && saved() == own })
        model.destination = .module("cpu", .dropdown)
        #expect(await waitUntil { fits(window, limit: limit) })

        // macOS saves the frame, so a closed window has its own height, and grows again.
        window.close()
        #expect(window.frame.size == usual.size)
        let reopened = try await HostApp.openSettings()
        #expect(reopened === window)
        #expect(await waitUntil { fits(window, limit: limit) })
    }

    /// Whether the window ends below the longer of its columns. Which one that is depends on what the
    /// module's dropdown shows; ``LongDropdownTests`` has one that is longer than the options.
    private func fits(_ window: NSWindow, limit: CGFloat) -> Bool {
        guard let preview = previewBottom(in: window), let options = optionsBottom(in: window) else { return false }
        return window.frame.height == limit || margin.contains(min(preview, options))
    }

    /// How far the preview's end is above the window's.
    private func previewBottom(in window: NSWindow) -> CGFloat? {
        window.contentView?.firstPreview.map { $0.convert($0.bounds, to: nil).minY }
    }

    /// How far the end of the last group of options is above the window's.
    private func optionsBottom(in window: NSWindow) -> CGFloat? {
        let names = AccessibilityElement(of: window).all.map { ($0, window.convertFromScreen($0.frame)) }
        // The groups are the widest things right of the sidebar and left of the preview.
        return names.filter { $0.0.role == NSAccessibility.Role.group.rawValue && $0.1.width == 374 }
            .map(\.1.minY).min()
    }

    // MARK: - A plain window

    @Test(arguments: [false, true])
    func withReduceMotionItGrowsInOneStep(reducesMotion: Bool) async throws {
        let sizer = windowSizer(reducesMotion: reducesMotion)
        let window = try plainWindow()
        defer { window.close() }
        sizer.follow(window)
        let steps = Steps(of: window)
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        #expect(steps.count == 1 || !reducesMotion)
        #expect(steps.count > 1 || reducesMotion)
        // An exception in the animation's own loop must not cut a task short.
        #expect(!steps.areInATask)
    }

    /// The mark in the tab bar moves at the same time, and must not stop until the window has its height.
    @Test func theAppGoesOnWhileTheWindowGrows() async throws {
        let sizer = windowSizer(reducesMotion: false)
        let window = try plainWindow()
        defer { window.close() }
        sizer.follow(window)
        let usual = window.contentLayoutRect.height
        var heights: Set<CGFloat> = []
        let timer = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
            MainActor.assumeIsolated { _ = heights.insert(window.contentLayoutRect.height) }
        }
        defer { timer.invalidate() }
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        #expect(heights.contains { $0 > usual && $0 < 500 })
    }

    /// Closed or taken hold of on the way, it is as high as it would have become, not somewhere between.
    @Test(arguments: [false, true])
    func aWindowOnItsWayIsNotLeftThere(isClosed: Bool) async throws {
        let screen = Screen(room: try #require(NSScreen.main).visibleFrame)
        let sizer = SettingsWindowSizer(mac: .init(reducesMotion: { false }, isMouseDown: { screen.isMouseDown }))
        let window = try plainWindow()
        defer { window.close() }
        let usual = window.frame.size
        sizer.follow(window)
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.frame.height > usual.height })
        #expect(window.contentLayoutRect.height < 500)
        if isClosed {
            window.close()
            #expect(window.frame.size == usual)
        } else {
            screen.isMouseDown = true
            let steps = Steps(of: window)
            #expect(await waitUntil { window.contentLayoutRect.height == 500 })
            #expect(steps.count == 1)
            screen.isMouseDown = false
            sizer.leave("cpu")
            #expect(await waitUntil { window.frame.size == usual })
        }
    }

    /// Should it take longer once than the window waits, no room is left below for that.
    @Test func aHeightTakenTooEarlyIsPutRight() async throws {
        let sizer = windowSizer(restTime: 0)
        let window = try plainWindow()
        defer { window.close() }
        sizer.follow(window)
        for (height, taken) in [(443.5, 444), (459.5, 460), (451.5, 452)] as [(CGFloat, CGFloat)] {
            sizer.open("cpu", needing: height)
            #expect(await waitUntil { window.contentLayoutRect.height == taken })
        }
    }

    /// From one long dropdown to the next, without the window's own height in between.
    @Test func theNextModulesPageCountsWhicheverComesFirst() async throws {
        let sizer = windowSizer()
        let window = try plainWindow()
        defer { window.close() }
        sizer.follow(window)
        let steps = Steps(of: window)
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        sizer.leave("cpu")
        sizer.open("disk", needing: 450)
        #expect(await waitUntil { window.contentLayoutRect.height == 450 })
        sizer.open("cpu", needing: 500)
        sizer.leave("disk")
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        #expect(steps.count == 3)
    }

    @Test func quittingLeavesTheWindowItsOwnHeight() async throws {
        let center = NotificationCenter()
        let sizer = windowSizer(center: center)
        let window = try plainWindow()
        defer { window.close() }
        let usual = window.frame
        sizer.follow(window)
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        center.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(window.frame == usual)
    }

    /// Moved, resized and saved by macOS, a grown window must not become the user's own.
    @Test func onlyTheUsersOwnFrameIsSaved() async throws {
        let window = try plainWindow(SavingWindow.self)
        defer { window.close() }
        _ = window.setFrameAutosaveName("settings")
        let own = window.frame
        let sizer = SettingsWindowSizer(mac: mac(saving: window))
        sizer.follow(window)
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        window.setFrameOrigin(CGPoint(x: own.minX + 40, y: window.frame.minY))
        try await Task.sleep(for: .milliseconds(100))
        // As after a crash now.
        #expect(window.savedFrames["settings"] == own)
        sizer.leave("cpu")
        #expect(await waitUntil { window.frame == own.offsetBy(dx: 40, dy: 0) })
        #expect(await waitUntil { window.savedFrames["settings"] == window.frame })
        window.setFrameOrigin(CGPoint(x: own.minX + 60, y: own.minY))
        #expect(await waitUntil { window.savedFrames["settings"] == own.offsetBy(dx: 60, dy: 0) })
    }

    /// On a screen with too little room for it the user's own height is kept, and so is a new place there.
    @Test func movedOnASmallerScreenTheWindowIsSavedWithTheUsersHeight() async throws {
        let screen = Screen(room: try #require(NSScreen.main).visibleFrame)
        let window = try plainWindow(SavingWindow.self)
        defer { window.close() }
        _ = window.setFrameAutosaveName("settings")
        let own = window.frame
        var mac = mac(saving: window)
        mac.room = { _ in screen.room }
        let sizer = SettingsWindowSizer(mac: mac)
        sizer.follow(window)
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        // macOS makes a window lower that its screen has no room for.
        screen.room.size.height = 350
        window.setFrame(CGRect(x: own.minX, y: own.maxY - 350, width: own.width, height: 350), display: false)
        sizer.leave("cpu")
        #expect(await waitUntil { window.savedFrames["settings"] == own })
        #expect(window.frame.height == 350)
        window.setFrameOrigin(CGPoint(x: own.minX + 40, y: window.frame.minY - 20))
        #expect(await waitUntil { window.savedFrames["settings"] == own.offsetBy(dx: 40, dy: -20) })
        #expect(window.frame.height == 350)
    }

    /// Growing moves a window up when there is no room below it, and it comes back down.
    @Test func lowOnTheScreenTheWindowComesBackWhereItWas() async throws {
        let screen = try #require(NSScreen.main).visibleFrame
        let sizer = windowSizer()
        let window = try plainWindow()
        defer { window.close() }
        window.setFrameOrigin(CGPoint(x: screen.minX, y: screen.minY + 10))
        let usual = window.frame
        sizer.follow(window)
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        #expect(window.frame.minY == screen.minY)
        #expect(window.frame.maxY > usual.maxY)
        sizer.leave("cpu")
        #expect(await waitUntil { window.frame == usual })
    }

    @Test func onASmallerScreenItIsFittedOnceTheWindowIsLetGo() async throws {
        let screen = Screen(room: try #require(NSScreen.main).visibleFrame)
        let sizer = SettingsWindowSizer(
            mac: .init(
                reducesMotion: { true }, isMouseDown: { screen.isMouseDown }, room: { _ in screen.room }))
        let window = try plainWindow()
        defer { window.close() }
        let usual = window.frame.size
        sizer.follow(window)
        sizer.open("cpu", needing: 500)
        #expect(await waitUntil { window.contentLayoutRect.height == 500 })
        let grown = window.frame.height
        screen.isMouseDown = true
        screen.room.size.height = 450
        NotificationCenter.default.post(name: NSWindow.didChangeScreenNotification, object: window)
        try await Task.sleep(for: .milliseconds(250))
        #expect(window.frame.height == grown)
        screen.isMouseDown = false
        #expect(await waitUntil { window.frame.height == 450 })
        sizer.leave("cpu")
        #expect(await waitUntil { window.frame.size == usual })
    }

    /// One that saves what `window` itself keeps no more.
    private func mac(saving window: SavingWindow) -> SettingsWindowSizer.Mac {
        SettingsWindowSizer.Mac(
            reducesMotion: { true }, isMouseDown: { false }, save: { window.savedFrames[$1] = $0 })
    }
}

/// A window that keeps what macOS would save of it in the app's settings: its frame, at each change
/// while it has a name to save it under. So it decides itself when that stops. That macOS stops too is
/// seen with the app's own window, in `theWindowIsAsHighAsADropdownNeeds`.
private final class SavingWindow: NSWindow {
    fileprivate(set) var savedFrames: [String: CGRect] = [:]
    private var name = ""

    override var frameAutosaveName: FrameAutosaveName { name }

    override func setFrameAutosaveName(_ name: FrameAutosaveName) -> Bool {
        self.name = name
        saveIfNamed()
        return true
    }

    override func setFrame(_ frame: NSRect, display flag: Bool) {
        super.setFrame(frame, display: flag)
        saveIfNamed()
    }

    override func setFrameOrigin(_ point: NSPoint) {
        super.setFrameOrigin(point)
        saveIfNamed()
    }

    private func saveIfNamed() {
        if !name.isEmpty { savedFrames[name] = frame }
    }
}

/// A display that a test makes smaller.
@MainActor
private final class Screen {
    var room: CGRect
    var isMouseDown = false

    init(room: CGRect) { self.room = room }
}

/// Counts how often a window's size changes.
@MainActor
final class Steps: NSObject {
    private(set) var count = 0
    /// Whether any of them happened inside a Swift task.
    private(set) var areInATask = false

    init(of window: NSWindow) {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(step), name: NSWindow.didResizeNotification, object: window)
    }

    @objc private func step() {
        count += 1
        if withUnsafeCurrentTask(body: { $0 != nil }) { areInATask = true }
    }
}

extension NSView {
    /// The first preview of a dropdown in it: the view behind it, which is as large.
    var firstPreview: NSView? {
        for view in subviews {
            if view is WindowPresence.PresenceView { return view }
            if let preview = view.firstPreview { return preview }
        }
        return nil
    }
}
