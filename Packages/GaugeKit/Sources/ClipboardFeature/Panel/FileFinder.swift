import Foundation
import GaugeCore
import os

/// Looks for the files of the history, for whoever asks. A disk that doesn't answer keeps a thread until it does, so
/// each disk is asked for one file at a time, and a few disks at once. Files on other disks don't wait for it.
final class FileFinder: Sendable {
    static let shared = FileFinder()

    /// How many disks are asked at the same time.
    private static let most = 4

    private struct State {
        /// What is to be done with each file that is being looked for, by its bookmark.
        var waiting: [Data: [@Sendable (URL?) -> Void]] = [:]
        /// The files whose turn is to come, by disk.
        var files: [String: ArraySlice<Data>] = [:]
        /// The disks that have some and aren't being asked, the one that waits longest first.
        var line: [String] = []
        /// How many disks are being asked.
        var asked = 0
        /// How often each disk answered, whoever asked.
        var answers: [String: Int] = [:]

        /// Puts a file in the line of its disk, unless it is being looked for already.
        mutating func add(_ bookmark: Data, on disk: String, _ found: @escaping @Sendable (URL?) -> Void) {
            waiting[bookmark, default: []].append(found)
            guard waiting[bookmark]?.count == 1 else { return }
            // A disk that is being asked has an entry too, if an empty one.
            if files[disk] == nil { line.append(disk) }
            files[disk, default: []].append(bookmark)
        }

        /// The next file to look for; nil without one, or when enough disks are being asked.
        mutating func next(atMost most: Int) -> (bookmark: Data, disk: String)? {
            guard asked < most, !line.isEmpty else { return nil }
            let disk = line.removeFirst()
            guard let bookmark = files[disk]?.popFirst() else { return nil }
            asked += 1
            return (bookmark, disk)
        }

        /// Notes that `disk` told of a file, and gives those who wait for that.
        mutating func answered(_ bookmark: Data, on disk: String) -> [@Sendable (URL?) -> Void] {
            asked -= 1
            answers[disk, default: 0] += 1
            if files[disk]?.isEmpty == false { line.append(disk) } else { files[disk] = nil }
            return waiting.removeValue(forKey: bookmark) ?? []
        }
    }

    /// Gives the file of a bookmark, or nil when it is gone.
    private let find: @Sendable (Data) -> URL?
    /// Gives the disk a bookmark's file is on, without asking that disk.
    private let volume: @Sendable (Data) -> String
    /// One of its own, so nobody else waits for its threads.
    private let queue = DispatchQueue(
        label: "\(Log.subsystem).clipboard.files", qos: .userInitiated, attributes: .concurrent)
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(
        find: @escaping @Sendable (Data) -> URL? = FileFinder.url,
        volume: @escaping @Sendable (Data) -> String = FileFinder.volume
    ) {
        self.find = find
        self.volume = volume
    }

    /// The files of `bookmarks`, in the same order, with nil for those that are gone. Each is looked for once, however
    /// many ask meanwhile. It waits for all of them, however long that takes; `watch` is told what is known by then.
    @concurrent func files(of bookmarks: [Data], telling watch: FileWatch = FileWatch()) async -> [URL?] {
        guard !bookmarks.isEmpty else { return [] }
        let disks = bookmarks.map(volume)
        watch.begin(on: disks) { [state] in state.withLock(\.answers) }
        let found = OSAllocatedUnfairLock(
            initialState: (files: [URL?](repeating: nil, count: bookmarks.count), left: bookmarks.count))
        await withCheckedContinuation { continuation in
            state.withLock { state in
                for (place, bookmark) in bookmarks.enumerated() {
                    state.add(bookmark, on: disks[place]) { file in
                        watch.found(file, at: place)
                        let isLast = found.withLock { found in
                            found.files[place] = file
                            found.left -= 1
                            return found.left == 0
                        }
                        if isLast { continuation.resume() }
                    }
                }
            }
            askNext()
        }
        return found.withLock(\.files)
    }

    /// Asks each disk in the line, as long as there aren't too many.
    private func askNext() {
        while let next = state.withLock({ $0.next(atMost: Self.most) }) {
            queue.async { [self] in
                let file = find(next.bookmark)
                let waiting = state.withLock { $0.answered(next.bookmark, on: next.disk) }
                for found in waiting { found(file) }
                askNext()
            }
        }
    }

    /// Where the file of `bookmark` is now, without asking the user for anything or mounting a disk. It asks the disk,
    /// so never call it on the main thread.
    static func url(of bookmark: Data) -> URL? {
        var isStale = false
        return try? URL(
            resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale)
    }

    // MARK: Disks

    /// Where the disk is mounted that had the file of `bookmark`. The bookmark itself knows the path, and macOS what
    /// is mounted, so neither asks a disk. Empty when there is no path.
    static func volume(of bookmark: Data) -> String {
        let values = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)
        return values?.path.map { volume(ofPath: $0, mounted: mounted()) } ?? ""
    }

    /// A folder in /Volumes where nothing is mounted is a disk of its own: a share can have come back under another
    /// name, and mustn't hold up the files of the startup disk.
    static func volume(ofPath path: String, mounted: [String]) -> String {
        let disk = mounted.filter { $0 == "/" || path == $0 || path.hasPrefix($0 + "/") }.max { $0.count < $1.count }
        let parts = path.split(separator: "/", maxSplits: 2)
        // not a text: the folder macOS puts disks in
        guard disk == nil || disk == "/", parts.count > 1, parts[0] == "Volumes" else { return disk ?? "" }
        return "/Volumes/\(parts[1])"
    }

    private static func mounted() -> [String] {
        var disks: UnsafeMutablePointer<statfs>?
        // It gives what is known of them, as waiting for news could take as long as the disk does.
        let count = getmntinfo_r_np(&disks, MNT_NOWAIT)
        defer { free(disks) }
        return UnsafeBufferPointer(start: disks, count: max(0, Int(count))).map { disk in
            withUnsafeBytes(of: disk.f_mntonname) { String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) ?? "" }
        }
    }
}
