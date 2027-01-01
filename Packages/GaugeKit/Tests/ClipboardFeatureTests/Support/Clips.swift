import AppKit

@testable import ClipboardFeature

/// Copied items for the tests of pasting.
enum Clips {
    /// A text, a link or a color, with what else the app gave of it.
    static func text(_ text: String, _ more: [NSPasteboard.PasteboardType: String] = [:]) -> Copied {
        var clip = StoreHarness.copied(text)
        clip.forms += more.sorted { $0.key.rawValue < $1.key.rawValue }.map { form($0.key, $0.value) }
        return clip
    }

    static func secret(_ text: String) -> Copied {
        var clip = StoreHarness.copied(text)
        clip.isSecret = true
        return clip
    }

    static func form(_ type: NSPasteboard.PasteboardType, _ text: String) -> ClipForm {
        ClipForm(type: type.rawValue, data: Data(text.utf8))
    }

    /// Runs `body` with files of these names in a folder of their own, which is deleted after it.
    static func withFiles<Value>(
        _ names: [String], isolation: isolated (any Actor)? = #isolation, _ body: ([URL]) async throws -> Value
    ) async throws -> Value {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "gauge-clipboard-tests/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = names.map { folder.appending(path: $0) }
        for file in files { try Data("x".utf8).write(to: file) }
        return try await body(files)
    }

    /// `files` as one item, as they are copied in Finder.
    static func files(_ files: [URL]) throws -> Copied {
        Copied(files: try files.map { ($0, try $0.bookmarkData()) }, source: ClipSource())
    }

    /// The same once they were looked for, with nil for one that is gone. They needn't exist.
    static func found(_ files: [URL?]) -> Copied {
        var clip = Copied(
            files: files.map { ($0 ?? URL(filePath: "/gone.txt"), Data()) }, source: ClipSource())
        clip.found = FoundFiles(files)
        return clip
    }

    /// One whose files are found at these names.
    static func found(_ names: String...) -> Copied { found(names.map { URL(filePath: "/made-up/\($0)") }) }
    /// One whose only file is gone.
    static var gone: Copied { found([nil]) }
}
