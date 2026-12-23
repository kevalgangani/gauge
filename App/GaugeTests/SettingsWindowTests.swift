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
            .appSwitcher, .module("memory", .menuBar), .about,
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

    /// Nothing else says what a module is for, now that its page has no header.
    @Test func theSidebarSaysWhatAModuleIsFor() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        let cpu = try #require(model.sidebarModules.first)
        let summary = String(localized: type(of: cpu.feature).summary)
        #expect(!summary.isEmpty)
        // A table hands its rows to VoiceOver one at a time, so they aren't among the window's.
        let sidebar = try #require(window.contentView.flatMap(outline(in:)))
        let rows = (0..<sidebar.numberOfRows).compactMap {
            sidebar.view(atColumn: 0, row: $0, makeIfNecessary: true)
        }
        let row = rows.first { AccessibilityElement(of: $0).all.contains { $0.text == "CPU" } }
        let name = AccessibilityElement(of: try #require(row)).all.first { $0.text == "CPU" }
        #expect(name?.help == summary)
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
