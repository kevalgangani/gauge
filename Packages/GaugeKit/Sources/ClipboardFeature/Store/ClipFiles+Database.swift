import Foundation
import SQLiteKit

/// The database's files: opening them, putting others in their place, and moving a newer Gauge's aside.
extension ClipFiles {
    private var database: URL { directory.appendingPathComponent(ClipStore.fileName) }
    /// Where a database is made that takes the place of a damaged one.
    private var draft: URL { directory.appendingPathComponent("Clipboard.draft.sqlite") }
    /// Where a newer Gauge's history is moved, laid out as it was.
    private var unsupported: URL {
        directory.appendingPathComponent(ClipStore.unsupportedFolderName, isDirectory: true)
    }
    /// The same while it is being moved. As long as this is there, all outside it belongs to the newer history.
    private var moving: URL { directory.appendingPathComponent("Clipboard.moving", isDirectory: true) }

    /// Whether there is one.
    var hasDatabase: Bool { Self.type(of: database) != nil }

    /// The database, made if there is none. One that a newer Gauge wrote is moved aside first. Throws a corruption
    /// error for a damaged one.
    func openDatabase() throws -> SQLiteDatabase {
        if Self.type(of: moving) == .typeDirectory { try moveAside() }
        try prepare()
        Self.removeFiles(of: draft)
        if let found = try open(database) { return found }
        Self.logger.notice("The history is from a newer Gauge; moving it aside")
        try moveAside()
        try prepare()
        guard let new = try open(database) else {
            // not a text: it is never shown
            throw SQLiteError.cantOpen("The newer file couldn't be moved aside")
        }
        return new
    }

    /// Makes an empty database in place of a damaged one.
    func replaceDatabase() throws -> SQLiteDatabase {
        Self.removeFiles(of: database)
        return try openDatabase()
    }

    /// Puts what can be read of a damaged database in a new one, lets `fill` add what is missing, and has it take the
    /// place of the old one. Throws a corruption error when more than the search's index is damaged; then, and after
    /// any other error, the old file is as it was.
    func rebuildDatabase(_ fill: (SQLiteDatabase) throws -> Void) throws {
        Self.removeFiles(of: draft)
        defer { Self.removeFiles(of: draft) }
        guard let new = try open(draft) else { return }
        defer { new.close() }
        try Self.removeLinks(to: database)
        try ClipSchema.copyTables(from: database.path, to: new)
        try new.transaction { try fill(new) }
        // not a text: it is never shown
        guard try ClipSchema.emptyLog(of: new) else { throw SQLiteError.cantOpen("The new file is in use") }
        new.close()
        // The old log is empty by now, so it can't be taken for the new file's, and the old file is whole without it.
        guard rename(draft.path, database.path) == 0 else {
            throw CocoaError(
                .fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(.init(rawValue: errno) ?? .EIO)])
        }
        for file in Self.fileSet(of: database).dropFirst() where Self.type(of: file) != nil { Self.remove(file) }
    }

    /// Whether a newer Gauge's history was moved aside.
    var hasUnsupported: Bool { Self.type(of: unsupported) != nil }

    /// Deletes a newer Gauge's history that was moved aside.
    func removeUnsupported() { Self.remove(unsupported) }

    /// Opens the database at `url`, made if there is none; nil when a newer Gauge wrote it.
    private func open(_ url: URL) throws -> SQLiteDatabase? {
        try Self.removeLinks(to: url)
        // SQLite gives its companion files the permissions of this one.
        if Self.type(of: url) == nil { try Data().write(to: url, options: .withoutOverwriting) }
        for file in Self.fileSet(of: url) where Self.type(of: file) != nil {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        let opened = try SQLiteDatabase(url: url)
        if try ClipSchema.open(opened) == .ready { return opened }
        opened.close()
        return nil
    }

    private static func fileSet(of url: URL) -> [URL] {
        ["", "-wal", "-shm", "-journal"].map { URL(fileURLWithPath: url.path + $0) }
    }

    /// Removes links in place of the files of `url`, and leaves alone what they lead to. SQLite would write there.
    private static func removeLinks(to url: URL) throws {
        for file in fileSet(of: url) where type(of: file) == .typeSymbolicLink {
            try FileManager.default.removeItem(atPath: file.path)
        }
    }

    private static func removeFiles(of url: URL) {
        for file in fileSet(of: url) where type(of: file) != nil { remove(file) }
    }

    /// Moves the database and the files it refers to into one folder, in place of any moved before. After a crash on
    /// the way, the next opening does the rest: nothing is made in the store's folder before that.
    private func moveAside() throws {
        if Self.type(of: moving) == .typeSymbolicLink { try FileManager.default.removeItem(atPath: moving.path) }
        try Self.makeFolder(moving)
        let sources = Self.fileSet(of: database) + [note] + Folder.allCases.map(url(of:))
        for source in sources where Self.type(of: source) != nil {
            try FileManager.default.moveItem(at: source, to: moving.appendingPathComponent(source.lastPathComponent))
        }
        if Self.type(of: unsupported) != nil { try FileManager.default.removeItem(atPath: unsupported.path) }
        try FileManager.default.moveItem(at: moving, to: unsupported)
    }
}
