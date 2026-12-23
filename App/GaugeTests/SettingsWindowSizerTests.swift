import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import Gauge

/// Pins that the Settings window grows for a long dropdown and gets its own height back, with the
/// app's own window and with a plain one.
@MainActor
@Suite(.serialized)
struct SettingsWindowSizerTests {
    /// What is free below the longer column: the same as above the preview, up to a whole point, and
    /// up to one more when a reading takes a little less room than the one the window grew for.
    private let margin: ClosedRange<CGFloat> = 20...22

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

        // The preview is the longer one.
        for section in order { customization.setShown(true, sectionID: section.id) }
        model.destination = .module("cpu", .dropdown)
        #expect(await settles { fits(window, limit: limit) { previewBottom(in: window) } })
        #expect(window.frame.height > usual.height)
        #expect(window.frame.height == limit || window.frame.maxY == usual.maxY)

        // With nothing in it the options are, and the window stays as it is until the tab is left.
        let grown = window.frame
        for section in order { customization.setShown(false, sectionID: section.id) }
        try await Task.sleep(for: .seconds(0.5))
        #expect(window.frame == grown)
        model.destination = .general
        #expect(await settles { window.frame.size == usual.size })
        model.destination = .module("cpu", .dropdown)
        #expect(await settles { fits(window, limit: limit) { optionsBottom(in: window) } })

        // A section that is turned on makes it grow at once.
        let short = window.frame.height
        for section in order { customization.setShown(true, sectionID: section.id) }
        #expect(
            await settles { window.frame.height > short && fits(window, limit: limit) { previewBottom(in: window) } })

        // macOS saves the frame, so a closed window has its own height, and grows again.
        window.close()
        #expect(window.frame.size == usual.size)
        let reopened = try await HostApp.openSettings()
        #expect(reopened === window)
        #expect(await settles { fits(window, limit: limit) { previewBottom(in: window) } })
    }

    private func fits(_ window: NSWindow, limit: CGFloat, _ bottom: () -> CGFloat?) -> Bool {
        window.frame.height == limit || bottom().map(margin.contains) == true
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
        let sizer = sizer(reducesMotion: reducesMotion)
        let window = try plainWindow()
        defer { window.close() }
        sizer.follow(window)
        let steps = Steps(of: window)
        sizer.open("cpu", needing: 500)
        #expect(await settles { window.contentLayoutRect.height == 500 })
        #expect(steps.count == 1 || !reducesMotion)
        #expect(steps.count > 1 || reducesMotion)
        // An exception in the animation's own loop must not cut a task short.
        #expect(!steps.areInATask)
    }

    /// From one long dropdown to the next, without the window's own height in between.
    @Test func theNextModulesPageCountsWhicheverComesFirst() async throws {
        let sizer = sizer()
        let window = try plainWindow()
        defer { window.close() }
        sizer.follow(window)
        let steps = Steps(of: window)
        sizer.open("cpu", needing: 500)
        #expect(await settles { window.contentLayoutRect.height == 500 })
        sizer.leave("cpu")
        sizer.open("disk", needing: 450)
        #expect(await settles { window.contentLayoutRect.height == 450 })
        sizer.open("cpu", needing: 500)
        sizer.leave("disk")
        #expect(await settles { window.contentLayoutRect.height == 500 })
        #expect(steps.count == 3)
    }

    @Test func quittingLeavesTheWindowItsOwnHeight() async throws {
        let center = NotificationCenter()
        let sizer = sizer(center: center)
        let window = try plainWindow()
        defer { window.close() }
        let usual = window.frame
        sizer.follow(window)
        sizer.open("cpu", needing: 500)
        #expect(await settles { window.contentLayoutRect.height == 500 })
        center.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(window.frame == usual)
    }

    /// Moved, resized and saved by macOS, a grown window must not become the user's own.
    @Test func onlyTheUsersOwnFrameIsSaved() async throws {
        let name = "test.gauge.sizer"
        let key = "NSWindow Frame test.gauge.sizer"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let saved = {
            UserDefaults.standard.string(forKey: key).map { $0.split(separator: " ").prefix(4).joined(separator: " ") }
        }
        let text = { (frame: CGRect) in
            [frame.minX, frame.minY, frame.width, frame.height].map { String(Int($0)) }.joined(separator: " ")
        }
        let window = try plainWindow()
        defer { window.close() }
        window.saveFrame(usingName: name)
        window.setFrameAutosaveName(name)
        let own = window.frame
        let sizer = sizer()
        sizer.follow(window)
        sizer.open("cpu", needing: 500)
        #expect(await settles { window.contentLayoutRect.height == 500 })
        window.setFrameOrigin(CGPoint(x: own.minX + 40, y: window.frame.minY))
        try await Task.sleep(for: .milliseconds(100))
        // As after a crash now.
        #expect(saved() == text(own))
        sizer.leave("cpu")
        #expect(await settles { window.frame == own.offsetBy(dx: 40, dy: 0) })
        #expect(await settles { saved() == text(window.frame) })
        window.setFrameOrigin(CGPoint(x: own.minX + 60, y: own.minY))
        #expect(await settles { saved() == text(own.offsetBy(dx: 60, dy: 0)) })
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
        #expect(await settles { window.contentLayoutRect.height == 500 })
        let grown = window.frame.height
        screen.isMouseDown = true
        screen.room.size.height = 450
        NotificationCenter.default.post(name: NSWindow.didChangeScreenNotification, object: window)
        try await Task.sleep(for: .milliseconds(250))
        #expect(window.frame.height == grown)
        screen.isMouseDown = false
        #expect(await settles { window.frame.height == 450 })
        sizer.leave("cpu")
        #expect(await settles { window.frame.size == usual })
    }

    /// A sizer that isn't held up by what is done with this Mac's mouse meanwhile.
    private func sizer(center: NotificationCenter = .default, reducesMotion: Bool = true) -> SettingsWindowSizer {
        SettingsWindowSizer(
            center: center, mac: .init(reducesMotion: { reducesMotion }, isMouseDown: { false }))
    }

    private func plainWindow() throws -> NSWindow {
        let screen = try #require(NSScreen.main).visibleFrame
        let window = NSWindow(
            contentRect: NSRect(x: screen.minX, y: screen.maxY - 440, width: 300, height: 400),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.orderFrontRegardless()
        return window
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
private final class Steps: NSObject {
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
    fileprivate var firstPreview: NSView? {
        for view in subviews {
            if view is WindowPresence.PresenceView { return view }
            if let preview = view.firstPreview { return preview }
        }
        return nil
    }
}
