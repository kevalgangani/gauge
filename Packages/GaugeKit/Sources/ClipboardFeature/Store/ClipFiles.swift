import Foundation
import GaugeCore
import os

/// The store's folder: the database, and the two folders with what is too large for it.
///
/// The names of the files in them are made here. None comes from what was copied, and one that isn't of this kind
/// is never used as a path, so nothing outside the two folders can be read or deleted through it. Nor through a link
/// that someone puts in place of one of them: each is looked at right before it is used.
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
        for folder in Folder.allCases { try secure(folder) }
    }

    /// Makes sure that `folder` is a folder of the store's own. A link to another one is removed, which leaves that
    /// one alone.
    private func secure(_ folder: Folder) throws {
        let url = url(of: folder)
        let type = Self.type(of: url)
        if type == .typeDirectory { return }
        if type != nil { try FileManager.default.removeItem(atPath: url.path) }
        try Self.makeFolder(url)
    }

    /// What is at `url`, without following a link; nil for nothing.
    static func type(of url: URL) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
    }

    static func makeFolder(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    func url(of folder: Folder) -> URL { directory.appendingPathComponent(folder.rawValue, isDirectory: true) }

    /// Where `file` is. For a name that the store didn't make, it is where there is never a file.
    func url(of file: File) -> URL {
        url(of: file.folder).appendingPathComponent(UUID(uuidString: file.name)?.uuidString ?? "none")
    }

    // MARK: Files

    /// Puts `data` in a new file. It is on the disk when this returns, so a row that names it is never there first.
    func write(_ data: Data, to folder: Folder) throws -> File {
        try secure(folder)
        let file = File(folder: folder, name: UUID().uuidString)
        let url = url(of: file)
        do {
            try data.write(to: url, options: .withoutOverwriting)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            try Self.flush(url)
        } catch {
            // A full disk leaves a part of it.
            remove([file])
            throw error
        }
        return file
    }

    /// Returns once what is in the file at `url` is on the disk.
    static func flush(_ url: URL) throws {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        // Some disks can't do the first, which also empties the disk's own memory.
        if fcntl(handle.fileDescriptor, F_FULLFSYNC) != 0 { try handle.synchronize() }
    }

    /// What is in `file`, or its first `limit` bytes; nil when it is gone.
    func read(_ file: File, limit: Int? = nil) throws -> Data? {
        guard Self.type(of: url(of: file.folder)) == .typeDirectory, Self.type(of: url(of: file)) == .typeRegular else {
            return nil
        }
        do {
            guard let limit else { return try Data(contentsOf: url(of: file)) }
            let handle = try FileHandle(forReadingFrom: url(of: file))
            defer { try? handle.close() }
            return try handle.read(upToCount: limit) ?? Data()
        } catch let error as CocoaError where [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code) {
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
        for file in files where Self.type(of: url(of: file.folder)) == .typeDirectory { Self.remove(url(of: file)) }
    }

    /// Deletes every file in the two folders that isn't one of `kept`. Folders in them stay: none is the store's.
    func removeAll(except kept: Set<File>) throws {
        for folder in Folder.allCases {
            try secure(folder)
            let folderURL = url(of: folder)
            for name in try FileManager.default.contentsOfDirectory(atPath: folderURL.path)
            where !kept.contains(File(folder: folder, name: name)) {
                let url = folderURL.appendingPathComponent(name)
                if Self.type(of: url) != .typeDirectory { Self.remove(url) }
            }
        }
    }

    /// Deletes what is at `url`; of a link, only the link. What stays is logged.
    static func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(atPath: url.path)
        } catch CocoaError.fileNoSuchFile {
            // What was to be done is done.
        } catch {
            logger.error("Couldn't delete a file of the history: \((error as NSError).code, privacy: .public)")
        }
    }

    /// The bytes that are free on the volume of `directory`; nil when that can't be told. What the system could
    /// make room for isn't counted: SQLite wouldn't get it in time.
    static func freeSpace(at directory: URL) -> Int64? {
        var directory = directory
        // A URL remembers what it was told before.
        directory.removeAllCachedResourceValues()
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity.map(Int64.init)
    }
}
