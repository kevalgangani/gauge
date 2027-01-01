import AppKit
import Foundation
import SQLiteKit
import os

@testable import ClipboardFeature

/// A store in a temporary folder of its own, with a clock the test sets.
struct StoreHarness: Sendable {
    /// The test's folder. The store's is inside it, so a test can see what happens around that.
    let parent: URL
    let store: ClipStore
    private let clock: OSAllocatedUnfairLock<Date>

    var directory: URL { parent.appending(path: "Clipboard", directoryHint: .isDirectory) }
    var file: URL { directory.appending(path: ClipStore.fileName) }

    /// Runs `body` with a store that is open, and removes its folder afterwards.
    static func run(
        prepare: (StoreHarness) throws -> Void = { _ in }, _ body: (StoreHarness) async throws -> Void
    ) async throws {
        let parent = FileManager.default.temporaryDirectory
            .appending(path: "gauge-clipboard-tests/\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: parent) }
        let harness = StoreHarness(parent: parent)
        try FileManager.default.createDirectory(at: harness.directory, withIntermediateDirectories: true)
        try prepare(harness)
        try await harness.store.open()
        try await body(harness)
    }

    private init(parent: URL) {
        let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSinceReferenceDate: 800_000_000))
        self.parent = parent
        self.clock = clock
        store = ClipStore(
            directory: parent.appending(path: "Clipboard", directoryHint: .isDirectory),
            now: { clock.withLock { $0 } })
    }

    var now: Date { clock.withLock { $0 } }

    func wait(_ seconds: TimeInterval) { clock.withLock { $0 += seconds } }

    /// Saves `text` a second after the last one.
    @discardableResult
    func save(_ text: String, from app: String? = nil, isSecret: Bool = false) async throws -> Clip {
        wait(1)
        var copied = Self.copied(text, from: app)
        copied.isSecret = isSecret
        return try await store.save(copied)
    }

    /// `text` as the reader gives it, with `styles` as its RTF.
    static func copied(_ text: String, styles: String? = nil, from app: String? = nil) -> Copied {
        let (kind, main) = ClipKind.find(in: text)
        var forms = [ClipForm(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(text.utf8))]
        if let styles {
            forms.append(ClipForm(type: NSPasteboard.PasteboardType.rtf.rawValue, data: Data(styles.utf8)))
        }
        return Copied(kind: kind, text: main, forms: forms, source: ClipSource(name: app))
    }

    /// A picture that is only bytes, `count` of them.
    static func picture(_ byte: UInt8 = 1, count: Int = 100_000) -> Copied {
        let form = ClipForm(type: NSPasteboard.PasteboardType.png.rawValue, data: Data(repeating: byte, count: count))
        return Copied(kind: .image, text: "", forms: [form], source: ClipSource())
    }

    /// The texts listed, the first first.
    func list(
        _ filter: ClipFilter = .all, kind: ClipKind? = nil, matching: String = ""
    ) async throws -> [String] {
        try await store.clips(filter, kind: kind, matching: matching, offset: 0, limit: 100).map(\.excerpt)
    }

    /// The names of the files in one of the store's folders.
    func files(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.appending(path: folder).path).sorted()
    }

    /// The store's file, through a connection of the test's own.
    func database() throws -> SQLiteDatabase { try SQLiteDatabase(url: file) }
}
