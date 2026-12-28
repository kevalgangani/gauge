import CoreGraphics
import Foundation

/// Lets the user choose an area of the screen, with the selection of macOS's own screenshots.
enum ScreenArea {
    /// A picture of the chosen area in a folder only the user can read; nil when it was cancelled. Whoever
    /// gets it deletes it with ``discard(_:)``.
    static func choose() async -> URL? {
        // With the selection and without a window's shadow.
        await picture(["-i", "-o"])
    }

    /// What macOS's `screencapture` takes with `arguments`, in a folder only the user can read; nil when there
    /// is no picture.
    static func picture(_ arguments: [String]) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gauge-text-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        let file = folder.appending(path: "area.png")
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/screencapture")
        // Without a sound.
        process.arguments = arguments + ["-x", "-t", "png", file.path]
        await withCheckedContinuation { continuation in
            process.terminationHandler = { _ in continuation.resume() }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume()
            }
        }
        guard FileManager.default.fileExists(atPath: file.path) else {
            discard(file)
            return nil
        }
        return file
    }

    static func discard(_ file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
}
