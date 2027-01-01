import Foundation
import GaugeCore
import SQLiteKit
import os

/// The store's folder: the database, and the two folders with what is too large for it.
///
/// The names of the files in them are made here. None comes from what was copied, and one that isn't of this kind
/// is never used as a path, so nothing outside the two folders can be read or deleted through it.
struct ClipFiles: Sendable {
    /// One of the folders.
    enum Folder: String, CaseIterable {
        // not a text: a folder
        case blobs = "Blobs"
        // not a text: a folder
        case previews = "Previews"
    }

    /// A file in one of the folders.
    struct File: Hashable {
        let folder: Folder
        let name: String
    }

    static let logger = Log.logger(category: "clipboard")

    let directory: URL

    /// Makes the folders. Only the user can look into them, and no backup keeps what was deleted here.
    func prepare() throws {
        try Self.makeFolder(directory)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var directory = directory
        try directory.setResourceValues(excluded)
        for folder in Folder.allCases {
            let url = url(of: folder)
            // A link to another folder would have that one cleaned. Removing it leaves the other folder alone.
            let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
            if let type, type != .typeDirectory { try FileManager.default.removeItem(atPath: url.path) }
            try Self.makeFolder(url)
        }
    }

    private static func makeFolder(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    func url(of folder: Folder) -> URL { directory.appendingPathComponent(folder.rawValue, isDirectory: true) }

    /// Where `file` is. For a name that the store didn't make, it is where there is never a file.
    func url(of file: File) -> URL {
        url(of: file.folder).appendingPathComponent(UUID(uuidString: file.name)?.uuidString ?? "none")
    }

    // MARK: Files

    /// Puts `data` in a new file.
    func write(_ data: Data, to folder: Folder) throws -> File {
        let file = File(folder: folder, name: UUID().uuidString)
        let url = url(of: file)
        do {
            try data.write(to: url, options: .withoutOverwriting)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            // A full disk leaves a part of it.
            remove([file])
            throw error
        }
        return file
    }

    /// What is in `file`; nil when it is gone.
    func read(_ file: File) throws -> Data? {
        do {
            return try Data(contentsOf: url(of: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    /// How large `file` is; 0 when it is gone.
    func size(of file: File) -> Int {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url(of: file).path)
        return attributes?[.size] as? Int ?? 0
    }

    /// Deletes `files`. One that stays is logged, and the next cleaning tries again.
    func remove(_ files: some Sequence<File>) {
        for file in files { Self.remove(url(of: file)) }
    }

    /// Deletes every file in the two folders that isn't one of `kept`. Folders in them stay: none is the store's.
    func removeAll(except kept: Set<File>) throws {
        for folder in Folder.allCases {
            let folderURL = url(of: folder)
            for name in try FileManager.default.contentsOfDirectory(atPath: folderURL.path)
            where !kept.contains(File(folder: folder, name: name)) {
                let url = folderURL.appendingPathComponent(name)
                let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
                if type != .typeDirectory { Self.remove(url) }
            }
        }
    }

    private static func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(atPath: url.path)
        } catch CocoaError.fileNoSuchFile {
            // What was to be done is done.
        } catch {
            logger.error("Couldn't delete a file of the history: \((error as NSError).code, privacy: .public)")
        }
    }

    // MARK: The database

    private var database: URL { directory.appendingPathComponent(ClipStore.fileName) }

    /// Opens the database or makes one. A damaged file is replaced, and one of a newer Gauge moved aside.
    func openDatabase() throws -> SQLiteDatabase {
        do {
            if let database = try existingDatabase() { return database }
        } catch let error as SQLiteError where error.isCorruption {
            Self.logger.error("The history is damaged, starting a new one: \(error.code, privacy: .public)")
            removeDatabase()
        }
        return try newDatabase()
    }

    /// Makes an empty database, in place of a damaged one if there is one.
    func replaceDatabase() throws -> SQLiteDatabase {
        removeDatabase()
        return try newDatabase()
    }

    private func newDatabase() throws -> SQLiteDatabase {
        guard let database = try existingDatabase() else {
            // not a text: it is never shown
            throw SQLiteError.cantOpen("The newer file couldn't be moved aside")
        }
        return database
    }

    /// The database, made if there is none; nil after moving aside one that a newer Gauge wrote.
    private func existingDatabase() throws -> SQLiteDatabase? {
        let path = database.path
        // SQLite gives its companion files the permissions of this one.
        if !FileManager.default.fileExists(atPath: path) { try Data().write(to: database) }
        for file in Self.fileSet(of: database) where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        let opened = try SQLiteDatabase(url: database)
        guard case .newer(let version) = try ClipSchema.open(opened) else { return opened }
        opened.close()
        Self.logger.notice("The history has the newer version \(version, privacy: .public); moving it aside")
        try moveAside()
        return nil
    }

    private static func fileSet(of url: URL) -> [URL] {
        ["", "-wal", "-shm"].map { URL(fileURLWithPath: url.path + $0) }
    }

    private func removeDatabase() {
        for file in Self.fileSet(of: database) { Self.remove(file) }
    }

    /// Moves the database and the files it refers to, in place of any moved before.
    private func moveAside() throws {
        let aside = directory.appendingPathComponent(ClipStore.unsupportedFileName)
        var moves = Array(zip(Self.fileSet(of: database), Self.fileSet(of: aside)))
        for folder in Folder.allCases {
            moves.append((url(of: folder), directory.appendingPathComponent(folder.rawValue + ".unsupported")))
        }
        for (source, target) in moves {
            Self.remove(target)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            try FileManager.default.moveItem(at: source, to: target)
        }
        try prepare()
    }
}
