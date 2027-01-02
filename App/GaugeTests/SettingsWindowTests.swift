import AppKit
import GaugeTestSupport
import GaugeUI
import Testing

@testable import Gauge

/// Opens the app's own Settings window and goes through its pages. The toolbar has a page's tabs
/// only on some pages, and macOS has crashed on it coming and going.
@MainActor
@Suite(.serialized)
struct SettingsWindowTests {
    @Test func theToolbarStaysWhileThePagesChange() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let before = model.destination
        defer { model.destination = before }
        model.destination = .general
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        let frame = window.frame
        let pages: [SettingsDestination] = [
            .general, .module("cpu", .menuBar), .module("cpu", .alerts), .combined, .module("network", .options),
            .appSwitcher, .clipboard, .copyText, .module("memory", .menuBar), .about,
        ]
        for page in pages {
            model.destination = page
            try await Task.sleep(for: .milliseconds(300))
            #expect(window.toolbar?.items.isEmpty == false, "\(page)")
            #expect(window.toolbarStyle == .unified)
            #expect(window.frame == frame, "\(page)")
            // The tabs are there exactly where the page has some.
            let tabs = AccessibilityElement(of: window).all.filter {
                $0.role == NSAccessibility.Role.radioButton.rawValue && $0.label == "Alerts"
            }
            #expect(tabs.count == (["cpu", "memory"].contains(moduleID(of: page)) ? 1 : 0), "\(page)")
        }
    }

    /// The tool's shortcuts are above the first tab's rows, and only there.
    @Test func clipboardHasItsFourTabs() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let before = model.destination
        defer { model.destination = before }
        model.destination = .clipboard
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        // A shortcut's name is the label of its field.
        func texts() -> [String] { AccessibilityElement(of: window).all.flatMap { [$0.text, $0.label] } }
        #expect(await waitUntil { texts().contains("Open at the edge of the screen") })
        #expect(Set(texts()).isSuperset(of: ["Show History", "Paste Next from Queue", "Permissions"]))
        let bar = try #require(tabBar(of: window))
        let titles = (0..<bar.segmentCount).map { bar.label(forSegment: $0) }
        #expect(titles == ["General", "Links", "Collections", "Privacy"])
        let rows = ["Show previews of links", "New Collection…", "Never save text with these words"]
        for (index, row) in rows.enumerated() {
            let tab = try #require(
                AccessibilityElement(of: window).all.first {
                    $0.role == NSAccessibility.Role.radioButton.rawValue && $0.label == titles[index + 1]
                })
            tab.press()
            #expect(await waitUntil { texts().contains(row) }, "\(row)")
            #expect(!texts().contains("Show History"), "\(row)")
        }
    }

    /// On a small screen there is less room than the window has at first.
    @Test func theWindowCanBeLowerThanItOpens() async throws {
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        let toolbar = window.frame.height - window.contentLayoutRect.height
        #expect(window.minSize.height - toolbar <= 620 || window.contentMinSize.height <= 620, "\(window.minSize)")
        let frame = window.frame
        window.setFrame(CGRect(origin: frame.origin, size: CGSize(width: frame.width, height: 400)), display: true)
        try await Task.sleep(for: .milliseconds(300))
        #expect(window.contentLayoutRect.height <= 620)
        window.setFrame(frame, display: true)
    }

    /// macOS draws the mark of the open tab deformed at first in a tab bar that has just been made. One
    /// that stays moves it from tab to tab.
    @Test func theTabBarStaysTheSameWhileTheTabsChange() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let before = model.destination
        defer { model.destination = before }
        model.destination = .module("cpu", .menuBar)
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        try await Task.sleep(for: .milliseconds(300))
        let bar = try #require(tabBar(of: window))
        let pages: [SettingsDestination] = [
            .module("cpu", .dropdown), .module("cpu", .alerts), .module("cpu", .menuBar), .module("memory", .menuBar),
            .module("network", .options), .general, .module("network", .menuBar), .combined, .appSwitcher, .clipboard,
            .about, .module("cpu", .alerts),
        ]
        for page in pages {
            model.destination = page
            try await Task.sleep(for: .milliseconds(300))
            #expect(tabBar(of: window) === bar, "\(page)")
        }
    }

    /// macOS keeps the closed window until Gauge quits; what it showed must not stay with it.
    @Test func aClosedWindowLetsGoOfItsViews() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let (before, hold) = (model.destination, SettingsWindowContent.holdAfterClosing)
        SettingsWindowContent.holdAfterClosing = .milliseconds(100)
        defer {
            model.destination = before
            SettingsWindowContent.holdAfterClosing = hold
        }
        model.destination = .module("cpu", .alerts)
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        try await Task.sleep(for: .milliseconds(300))
        let size = window.frame.size
        var isGone = try await closingLetsGoOfTheSidebar(of: window)
        if !isGone {
            // An event, such as a click, can hold that one until the last test ends: all of them run within one
            // call of AppKit's, which empties its autorelease pool only when it returns. In the app that is after
            // every event. What Gauge itself held, it would hold of the next sidebar too.
            _ = try await HostApp.openSettings()
            try await Task.sleep(for: .milliseconds(300))
            isGone = try await closingLetsGoOfTheSidebar(of: window)
        }
        #expect(isGone)

        let again = try await HostApp.openSettings()
        #expect(again === window)
        #expect(await waitUntil { window.contentView.flatMap(outline(in:)) != nil && tabBar(of: window) != nil })
        #expect(tabBar(of: window)?.selectedSegment == 2)
        #expect(window.frame.size == size)
    }

    private func closingLetsGoOfTheSidebar(of window: NSWindow) async throws -> Bool {
        weak var sidebar = try #require(window.contentView.flatMap(outline(in:)))
        window.close()
        return await waitUntil { sidebar == nil }
    }

    private func tabBar(of window: NSWindow) -> NSSegmentedControl? {
        func first(in view: NSView) -> NSSegmentedControl? {
            view as? NSSegmentedControl ?? view.subviews.lazy.compactMap(first).first
        }
        return window.toolbar?.items.lazy.compactMap(\.view).compactMap(first).first
    }

    /// Nothing else says what a page is for, now that it has no header.
    @Test func theSidebarSaysWhatEveryPageIsFor() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        var expected = [
            "General": "Startup, update frequency, units, menu bar order, history and shortcuts.",
            "Combined": "One menu bar item that shows several readings side by side. Saves room next to the notch.",
            "App Switcher": "Switch between apps and windows with ⌘Tab, with previews.",
            "Copy Text": "Choose an area of the screen, and its text is on the clipboard.",
            "Clipboard": "Everything you copy, to find and paste again. It stays on this Mac.",
            "About": "Version, licence, source code and updates.",
        ]
        for module in model.sidebarModules {
            let type = type(of: module.feature)
            expected[String(localized: type.displayName)] = String(localized: type.summary)
        }
        // A table hands its rows to VoiceOver one at a time, so they aren't among the window's.
        let sidebar = try #require(window.contentView.flatMap(outline(in:)))
        let rows = (0..<sidebar.numberOfRows).compactMap {
            sidebar.view(atColumn: 0, row: $0, makeIfNecessary: true)
        }
        let names = rows.flatMap { AccessibilityElement(of: $0).all }
            .filter { $0.role == NSAccessibility.Role.staticText.rawValue }
        let titles = names.map(\.text)
        #expect(titles.drop { $0 != "Copy Text" }.dropFirst().first == "Clipboard")
        for (title, summary) in expected {
            #expect(names.first { $0.text == title }?.help == summary, "\(title)")
        }
    }

    private func outline(in view: NSView) -> NSOutlineView? {
        for view in view.subviews {
            if let outline = view as? NSOutlineView ?? outline(in: view) { return outline }
        }
        return nil
    }

    private func moduleID(of page: SettingsDestination) -> String {
        if case .module(let id, _) = page { id.rawValue } else { "" }
    }
}
