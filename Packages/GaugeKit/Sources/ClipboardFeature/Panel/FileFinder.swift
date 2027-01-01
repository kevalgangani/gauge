import Foundation
import GaugeCore
import os

/// Looks for the files of the history, for whoever asks. A disk that doesn't answer keeps a thread until it does, so
/// each disk is asked for one file at a time, and a few disks at once. Files on other disks don't wait for it.
final class FileFinder: Sendable {
    static let shared = FileFinder()

    /// How many disks are asked at the same time.
    private static let most = 4

    /// Somebody who waits for a file, and the number of the request it is part of.
    private struct Waiter {
        let request: Int
        let found: @Sendable (URL?) -> Void
    }

    private struct State {
        /// Who waits for each file that is in a line or being looked for, by its bookmark. Nobody may be left for the
        /// latter.
        var waiting: [Data: [Waiter]] = [:]
        /// The files whose turn is to come, by disk.
        var files: [String: ArraySlice<Data>] = [:]
        /// The disks that have some and aren't being asked, the one that waits longest first.
        var line: [String] = []
        /// How many disks are being asked.
        var asked = 0
        /// How often each disk answered, whoever asked.
        var answers: [String: Int] = [:]
        /// The number of the last request.
        var requests = 0

        /// Puts a file in the line of its disk, unless it is there or being looked for already.
        mutating func add(_ bookmark: Data, on disk: String, _ waiter: Waiter) {
            let isKnown = waiting[bookmark] != nil
            waiting[bookmark, default: []].append(waiter)
            guard !isKnown else { return }
            // A disk that is being asked has an entry too, if an empty one.
            if files[disk] == nil { line.append(disk) }
            files[disk, default: []].append(bookmark)
        }

        /// Takes the files out of the lines of `disks` that only `request` waited for.
        mutating func drop(_ request: Int, _ bookmarks: [Data], on disks: Set<String>) {
            for bookmark in Set(bookmarks) { waiting[bookmark]?.removeAll { $0.request == request } }
            for disk in disks {
                guard let files = files[disk] else { continue }
                let unwanted = Set(files.filter { waiting[$0]?.isEmpty != false })
                for bookmark in unwanted { waiting[bookmark] = nil }
                let left = files.filter { !unwanted.contains($0) }
                let isInLine = line.contains(disk)
                self.files[disk] = left.isEmpty && isInLine ? nil : left[...]
                if left.isEmpty, isInLine { line.removeAll { $0 == disk } }
            }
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
        mutating func answered(_ bookmark: Data, on disk: String) -> [Waiter] {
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
    ///
    /// When the task is canceled it returns at once, with nil for what isn't known, and what nobody else waits for
    /// isn't looked for any more.
    @concurrent func files(of bookmarks: [Data], telling watch: FileWatch = FileWatch()) async -> [URL?] {
        guard !bookmarks.isEmpty else { return [] }
        let disks = bookmarks.map(volume)
        watch.begin(on: disks) { [state] in state.withLock(\.answers) }
        let request = state.withLock { state in
            state.requests += 1
            return state.requests
        }
        let answer = Answer(count: bookmarks.count)
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                answer.wait(continuation)
                state.withLock { state in
                    // Canceled before this, it would stay in the line. Canceled after it, it is taken out.
                    guard !answer.isOver else { return }
                    for (place, bookmark) in bookmarks.enumerated() {
                        let waiter = Waiter(request: request) { file in
                            watch.found(file, at: place)
                            answer.found(file, at: place)
                        }
                        state.add(bookmark, on: disks[place], waiter)
                    }
                }
                askNext()
            }
        } onCancel: {
            answer.end()
            state.withLock { $0.drop(request, bookmarks, on: Set(disks)) }
        }
        return answer.files
    }

    /// Whether `count` searches wait for the file of `bookmark`.
    func isWaited(for bookmark: Data, by count: Int) -> Bool { state.withLock { $0.waiting[bookmark]?.count == count } }

    /// Asks each disk in the line, as long as there aren't too many.
    private func askNext() {
        while let next = state.withLock({ $0.next(atMost: Self.most) }) {
            queue.async { [self] in
                let file = find(next.bookmark)
                let waiting = state.withLock { $0.answered(next.bookmark, on: next.disk) }
                for waiter in waiting { waiter.found(file) }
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

/// What is found of the files that somebody waits for.
private final class Answer: Sendable {
    private struct State {
        var files: [URL?]
        var left: Int
        var isOver = false
        var continuation: CheckedContinuation<Void, Never>?

        mutating func end() -> CheckedContinuation<Void, Never>? {
            isOver = true
            defer { continuation = nil }
            return continuation
        }
    }

    private let state: OSAllocatedUnfairLock<State>

    init(count: Int) {
        state = OSAllocatedUnfairLock(initialState: State(files: Array(repeating: nil, count: count), left: count))
    }

    var files: [URL?] { state.withLock(\.files) }
    /// Whether nobody waits for it any more.
    var isOver: Bool { state.withLock(\.isOver) }

    /// Resumes `continuation` once all are found, or at ``end()``.
    func wait(_ continuation: CheckedContinuation<Void, Never>) {
        let isOver = state.withLock { state in
            if !state.isOver { state.continuation = continuation }
            return state.isOver
        }
        if isOver { continuation.resume() }
    }

    func found(_ file: URL?, at place: Int) {
        let waiting = state.withLock { state -> CheckedContinuation<Void, Never>? in
            guard !state.isOver else { return nil }
            state.files[place] = file
            state.left -= 1
            return state.left == 0 ? state.end() : nil
        }
        waiting?.resume()
    }

    func end() { state.withLock { $0.end() }?.resume() }
}
