import AppKit
import GaugeCore
import os

/// Opens apps, as clicking their Dock icon does, and logs when one can't be opened.
@MainActor
enum ApplicationOpener {
    private nonisolated static let logger = Log.logger(category: "ui")

    /// Opens the app with `bundleIdentifier`. Returns false, after passing a message to
    /// `report`, when no such app is installed. Only for apps Gauge itself names.
    @discardableResult
    static func open(bundleIdentifier: String, report: @escaping @Sendable (String) -> Void = log) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            // not a text: written to the log.
            report("App not found: \(bundleIdentifier)")
            return false
        }
        open(at: url)
        return true
    }

    /// Opens the app at `url`. Which one it is stays private in the log: the user chose it, or it runs.
    static func open(at url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            let name = url.lastPathComponent
            logger.error("Couldn't open \(name, privacy: .private): \(String(describing: error), privacy: .private)")
        }
    }

    private nonisolated static func log(_ message: String) { logger.error("\(message, privacy: .public)") }
}
