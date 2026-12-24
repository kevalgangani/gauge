import AppKit
import GaugeCore
import os

/// Opens apps, as clicking their Dock icon does, and logs when one can't be opened.
@MainActor
enum ApplicationOpener {
    private nonisolated static let logger = Log.logger(category: "ui")

    /// Opens the app with `bundleIdentifier`. Returns false, after passing a message to
    /// `report`, when no such app is installed; a later launch failure is reported too.
    @discardableResult
    static func open(bundleIdentifier: String, report: @escaping @Sendable (String) -> Void = log) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            // not a text: written to the log.
            report("App not found: \(bundleIdentifier)")
            return false
        }
        open(at: url, report: report)
        return true
    }

    /// Opens the app at `url`.
    static func open(at url: URL, report: @escaping @Sendable (String) -> Void = log) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            // not a text: written to the log.
            if let error { report("Couldn't open \(url.lastPathComponent): \(String(describing: error))") }
        }
    }

    private nonisolated static func log(_ message: String) { logger.error("\(message, privacy: .public)") }
}
