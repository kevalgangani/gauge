import Foundation
import GaugeCore
import os

/// Looks for the files of the history, for whoever asks. A disk that doesn't answer keeps a thread until it does, so
/// each disk is asked for one file at a time, and a few disks at once. Files on other disks don't wait for it.
final class FileFinder: Sendable {
    static let shared = FileFinder()

    /// How long a disk has to answer whoever waits for it.
    static let answerTime: Duration = .seconds(2)
    /// How many disks are asked at the same time.
    private static let most = 4

    private struct State {
        /// Those who wait for a file that is being looked for, by its bookmark.
        var waiting: [Data: [CheckedContinuation<URL?, Never>]] = [:]
        /// The files whose turn is to come, with their disks.
        var line: [(bookmark: Data, volume: String)] = []
        /// The disks that are being asked.
        var asked: Set<String> = []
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
        find: @escaping @Sendable (Data) -> URL? = ClipJoiner.url,
        volume: @escaping @Sendable (Data) -> String = FileFinder.volume
    ) {
        self.find = find
        self.volume = volume
    }

    /// The files of `bookmarks` that are still there, in the same order.
    func files(of bookmarks: [Data]) async -> [URL] {
        await withTaskGroup(of: (Int, URL?).self) { group in
            for (place, bookmark) in bookmarks.enumerated() {
                group.addTask { (place, await self.file(of: bookmark)) }
            }
            var found: [Int: URL] = [:]
            for await (place, file) in group { found[place] = file }
            return bookmarks.indices.compactMap { found[$0] }
        }
    }

    /// Looks for it once, however many ask meanwhile.
    private func file(of bookmark: Data) async -> URL? {
        let volume = volume(bookmark)
        return await withCheckedContinuation { continuation in
            state.withLock { state in
                state.waiting[bookmark, default: []].append(continuation)
                if state.waiting[bookmark]?.count == 1 { state.line.append((bookmark, volume)) }
            }
            askNext()
        }
    }

    /// Asks each disk in the line that isn't being asked, as long as there aren't too many.
    private func askNext() {
        while let next = takeNext() {
            queue.async { [self] in
                let file = find(next.bookmark)
                let waiting = state.withLock { state in
                    state.asked.remove(next.volume)
                    return state.waiting.removeValue(forKey: next.bookmark) ?? []
                }
                for one in waiting { one.resume(returning: file) }
                askNext()
            }
        }
    }

    private func takeNext() -> (bookmark: Data, volume: String)? {
        state.withLock { state in
            guard state.asked.count < Self.most,
                let place = state.line.firstIndex(where: { !state.asked.contains($0.volume) })
            else { return nil }
            let next = state.line.remove(at: place)
            state.asked.insert(next.volume)
            return next
        }
    }

    // MARK: Disks

    /// Where the disk is mounted that had the file of `bookmark`. The bookmark itself knows the path, and macOS what
    /// is mounted, so neither asks a disk. Empty when there is no path.
    static func volume(of bookmark: Data) -> String {
        let values = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)
        return values?.path.map { volume(ofPath: $0, mounted: mounted()) } ?? ""
    }

    static func volume(ofPath path: String, mounted: [String]) -> String {
        mounted.filter { $0 == "/" || path == $0 || path.hasPrefix($0 + "/") }.max { $0.count < $1.count } ?? ""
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

extension Mac {
    /// What `work` gives, or nil when that takes longer than `limit`. The work goes on all the same.
    func answer<Value: Sendable>(
        within limit: Duration, of work: @escaping @Sendable () async -> Value
    ) async -> Value? {
        let (answers, answer) = AsyncStream.makeStream(of: Value.self)
        let clock = Task {
            await sleep(limit)
            answer.finish()
        }
        Task {
            answer.yield(await work())
            answer.finish()
        }
        defer { clock.cancel() }
        for await value in answers { return value }
        return nil
    }
}
