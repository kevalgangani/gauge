import AppKit
import UniformTypeIdentifiers

/// Asks the user to choose apps, starting in /Applications.
public enum AppPicker {
    /// Shows macOS's open panel and returns the chosen apps, or none when the user cancels.
    @MainActor public static func choose(allowsSeveral: Bool) -> [URL] {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = allowsSeveral
        panel.prompt = String(localized: "Add", bundle: .module)
        return panel.runModal() == .OK ? panel.urls : []
    }
}
