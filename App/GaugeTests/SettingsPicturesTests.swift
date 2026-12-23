import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Takes pictures of the app's own Settings window with this Mac's readings, for a visual check:
/// settings-<page>-<tab>-{light,dark}.png in GAUGE_RENDER_DIR. Does nothing without it.
///
/// `xcodebuild test` passes the folder on when it is given as TEST_RUNNER_GAUGE_RENDER_DIR.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"] != nil))
struct SettingsPicturesTests {
    /// The test host is the app itself; SwiftUI keeps its delegate behind one of its own.
    private var app: AppDelegate? {
        NSApp.delegate.flatMap { Mirror(reflecting: $0).children.first { $0.label == "appDelegate" }?.value }
            as? AppDelegate
    }

    @Test func everyModulePage() async throws {
        let app = try #require(app)
        let domain = try #require(Bundle.main.bundleIdentifier)
        let saved = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        defer { UserDefaults.standard.setPersistentDomain(saved, forName: domain) }
        let model = app.settingsModel
        let cpu = try #require(model.modules.first { $0.id == "cpu" })
        model.addItem(try #require(model.entry(id: "cpu.load")).item, in: cpu)

        // The graphs need a few readings.
        try await Task.sleep(for: .seconds(15))
        for isDark in [false, true] {
            // Set before the window opens: glass that is there already keeps some of its old look.
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            let window = try await openSettings(app)
            defer { window.close() }
            for module in model.sidebarModules {
                for tab in model.tabs(of: module) {
                    model.destination = .module(module.id, tab)
                    // A preview's process list needs two readings of its own.
                    if tab == .dropdown { try await Task.sleep(for: .seconds(5)) }
                    try await WindowRenderer.write(
                        window, named: "settings-\(module.id.rawValue)-\(tab.rawValue)", isDark: isDark)
                }
            }
            model.destination = .general
            try await WindowRenderer.write(window, named: "settings-general", isDark: isDark)
            model.destination = .combined
            try await WindowRenderer.write(window, named: "settings-combined", isDark: isDark)
        }
    }

    private func openSettings(_ app: AppDelegate) async throws -> NSWindow {
        _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        try await Task.sleep(for: .seconds(1))
        return try #require(
            NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" })
    }
}
