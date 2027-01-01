import AppKit
import Foundation
import SQLiteKit
import Testing
import os

@testable import ClipboardFeature

extension ClipStore {
    /// Saves a picture with its size, as the recorder does.
    func saveMeasured(_ copied: Copied) async throws -> Clip {
        let size = await PictureHelper(program: nil).size(of: copied.forms.first?.data ?? Data())
        return try save(copied, size: size)
    }
}

/// A store in a temporary folder of its own, with a clock the test sets.
struct StoreHarness: Sendable {
    /// The test's folder. The store's is inside it, so a test can see what happens around that.
    let parent: URL
    let store: ClipStore
    private let clock: OSAllocatedUnfairLock<Date>
    /// Until when the store waits in the middle of its next change; nil when it doesn't.
    private let holdEnd: OSAllocatedUnfairLock<ContinuousClock.Instant?>
    /// Whether it does so now.
    private let isStuck: OSAllocatedUnfairLock<Bool>
    /// What the store is told is free on its volume, one after the other; the last one stays. Empty for what is.
    private let space: OSAllocatedUnfairLock<[Int64]>
    /// Happens whenever it asks for that, as it does in the middle of a rewrite.
    private let asking: OSAllocatedUnfairLock<ClipStore.Hook>
    /// Happens whenever it asks for the time, as it does in the middle of a clearing.
    private let timing: OSAllocatedUnfairLock<ClipStore.Hook>

    var directory: URL { parent.appending(path: "Clipboard", directoryHint: .isDirectory) }
    var file: URL { directory.appending(path: ClipStore.fileName) }

    /// Runs `body` with a store that is open, and removes its folder afterwards. Inside another one it
    /// fails; see ``StoreTurns``.
    static func run(
        isolation: isolated (any Actor)? = #isolation, prepare: (StoreHarness) throws -> Void = { _ in },
        _ body: (StoreHarness) async throws -> Void
    ) async throws {
        if StoreTurns.hasTurn { throw StoreTurns.Nested() }
        await StoreTurns.shared.take()
        defer { StoreTurns.shared.giveBack() }
        try await StoreTurns.$hasTurn.withValue(true) { try await runAlone(prepare: prepare, body) }
    }

    private static func runAlone(
        isolation: isolated (any Actor)? = #isolation, prepare: (StoreHarness) throws -> Void,
        _ body: (StoreHarness) async throws -> Void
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
        let space = OSAllocatedUnfairLock<[Int64]>(initialState: [])
        self.parent = parent
        let holdEnd = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
        self.clock = clock
        self.holdEnd = holdEnd
        let isStuck = OSAllocatedUnfairLock(initialState: false)
        self.isStuck = isStuck
        self.space = space
        let asking = OSAllocatedUnfairLock(initialState: ClipStore.Hook())
        self.asking = asking
        let timing = OSAllocatedUnfairLock(initialState: ClipStore.Hook())
        self.timing = timing
        store = ClipStore(
            directory: parent.appending(path: "Clipboard", directoryHint: .isDirectory),
            now: {
                // The store runs elsewhere. Views ask for the time too, and go on.
                while !Thread.isMainThread, let end = holdEnd.withLock({ $0 }), .now < end {
                    isStuck.withLock { $0 = true }
                    usleep(200)
                }
                isStuck.withLock { $0 = false }
                timing.withLock { $0 }.run()
                return clock.withLock { $0 }
            },
            freeSpace: { directory in
                asking.withLock { $0 }.run()
                let told = space.withLock { $0.count > 1 ? $0.removeFirst() : $0.first }
                return told ?? ClipFiles.freeSpace(at: directory)
            })
    }

    var now: Date { clock.withLock { $0 } }

    /// Makes the store slow: whatever asks for the time, as saving does, goes on only after ``letGo()``. Without that
    /// it goes on after `limit`: a test that hangs would take the thread from all others.
    func hold(atMost limit: Duration = .seconds(30)) { holdEnd.withLock { $0 = .now + limit } }
    var isHolding: Bool { isStuck.withLock { $0 } }
    func letGo() { holdEnd.withLock { $0 = nil } }

    func wait(_ seconds: TimeInterval) { clock.withLock { $0 += seconds } }

    /// Tells the store that so many bytes are free each time it asks, and the last one from then on. None for what is.
    func setFreeSpace(_ bytes: Int64...) { space.withLock { $0 = bytes } }

    /// Enough to delete a few items, and too little to write the file anew.
    static let tooLittleToRewrite: Int64 = 10_000_000

    func whenAskedForSpace(_ action: @escaping @Sendable () -> Void) { asking.withLock { $0.run = action } }

    func whenAskedForTime(_ action: @escaping @Sendable () -> Void) { timing.withLock { $0.run = action } }

    /// Has the next rewrite wait in its middle, when the index is done and the file isn't, until it is told to stop.
    /// If nobody does that, it goes on after 10 seconds. `deletions`: how many transactions delete something before.
    /// Each asks for the space too. Returns whether it waits or has waited.
    func holdRewrite(after deletions: Int = 0) async -> @Sendable () -> Bool {
        let interrupter = await store.interrupter
        let asked = OSAllocatedUnfairLock(initialState: 0)
        whenAskedForSpace {
            let count = asked.withLock { asked in
                asked += 1
                return asked
            }
            guard count == deletions + 2 else { return }
            for _ in 0..<10_000 where !interrupter.isStopped { usleep(1_000) }
        }
        return { asked.withLock { $0 } >= deletions + 2 }
    }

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

    /// Another store in the same folder, as after a restart.
    func reopened() async throws -> ClipStore {
        let store = another()
        try await store.open()
        return store
    }

    /// The same before it is opened.
    func another() -> ClipStore { ClipStore(directory: directory, now: { clock.withLock { $0 } }) }

    var files: ClipFiles { ClipFiles(directory: directory) }

    /// Whether `text` is anywhere in the database's file or in its log.
    func isOnDisk(_ text: String, in suffixes: [String] = ["", "-wal"]) throws -> Bool {
        try suffixes.contains { suffix in
            let file = URL(filePath: file.path + suffix)
            guard FileManager.default.fileExists(atPath: file.path) else { return false }
            return try Data(contentsOf: file).range(of: Data(text.utf8)) != nil
        }
    }

    /// Checks that the search's index is sound and knows nothing of an item that isn't there.
    func expectSoundIndex() throws {
        let database = try database()
        #expect(throws: Never.self) { try database.execute("INSERT INTO search(search) VALUES('integrity-check')") }
        #expect(try database.scalarText("PRAGMA quick_check") == "ok")
        try database.execute("CREATE VIRTUAL TABLE temp.entries USING fts5vocab(main, search, instance)")
        let left = "SELECT COUNT(*) FROM entries WHERE doc NOT IN (SELECT id FROM clips WHERE NOT isSecret)"
        #expect(try database.scalarInteger(left) == 0)
        try expectFreshIndex(in: database)
    }

    /// Checks that the index has byte for byte what one has that is made only of the texts that are there. A piece of
    /// a deleted text can be in it with a mark that it is deleted, which SQLite's own checks don't mention.
    private func expectFreshIndex(in database: SQLiteDatabase) throws {
        // The rows before are the index's own notes.
        let pieces = "SELECT id, block FROM search_data WHERE id > 10 ORDER BY id"
        func read(_ database: SQLiteDatabase) throws -> [Int64: Data] {
            let rows = try database.rows(pieces) { ($0.int64(at: 0), $0.data(at: 1)) }
            return Dictionary(uniqueKeysWithValues: rows)
        }
        let fresh = try SQLiteDatabase(url: URL(filePath: ":memory:", relativeTo: nil))
        try fresh.execute("CREATE VIRTUAL TABLE search USING fts5(content, tokenize='trigram')")
        for (id, text) in try database.rows(
            "SELECT id, c0 FROM search_content", read: { ($0.int64(at: 0), $0.text(at: 1)) })
        {
            try fresh.run("INSERT INTO search(rowid, content) VALUES (?, ?)", id, text)
        }
        try fresh.execute("INSERT INTO search(search) VALUES('rebuild')")
        let (found, expected) = (try read(database), try read(fresh))
        #expect(found == expected, "\(found.count) pieces instead of \(expected.count)")
    }

    /// Overwrites every page of the tables whose names start with `prefix`. What is in the log hides the damage.
    func damage(_ prefix: String, emptiesLog: Bool = true) throws {
        let pages: [Int64]
        do {
            let database = try database()
            if emptiesLog { _ = try database.scalarInteger("PRAGMA wal_checkpoint(TRUNCATE)") }
            pages = try database.rows(
                "SELECT pageno FROM dbstat WHERE name LIKE ? || '%'", prefix, read: { $0.int64(at: 0) })
        }
        #expect(!pages.isEmpty)
        let handle = try FileHandle(forWritingTo: file)
        for page in pages {
            try handle.seek(toOffset: UInt64(page - 1) * 4_096)
            try handle.write(contentsOf: Data(repeating: 7, count: 4_096))
        }
        try handle.close()
    }

    /// The store's file, through a connection of the test's own.
    func database() throws -> SQLiteDatabase { try SQLiteDatabase(url: file) }
}
