import AppKit
import Testing

@testable import Gauge

/// The app the tests run in, for tests of its own Settings window.
@MainActor
enum HostApp {
    /// SwiftUI keeps the app's delegate behind one of its own.
    static var delegate: AppDelegate? {
        NSApp.delegate.flatMap { Mirror(reflecting: $0).children.first { $0.label == "appDelegate" }?.value }
            as? AppDelegate
    }

    /// Opens Settings as opening Gauge again does, and returns its window.
    static func openSettings() async throws -> NSWindow {
        _ = try #require(delegate).applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        try await Task.sleep(for: .seconds(1))
        return try #require(
            NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" })
    }
}
