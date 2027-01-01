import Foundation
import GaugeCore
import os

/// Looks for the files of the history, for whoever asks. A disk that doesn't answer keeps a thread until it does, so
/// there are at most two, and nobody else waits for those.
final class FileFinder: Sendable {
    static let shared = FileFinder()

    /// How many files are looked for at the same time.
    private static let most = 2

    /// Gives the file of a bookmark, or nil when it is gone.
    private let find: @Sendable (Data) -> URL?
    private let queue: OperationQueue
    /// Those who wait for a file that is being looked for, by its bookmark.
    private let waiting = OSAllocatedUnfairLock<[Data: [CheckedContinuation<URL?, Never>]]>(initialState: [:])

    init(find: @escaping @Sendable (Data) -> URL? = ClipJoiner.url) {
        self.find = find
        queue = OperationQueue()
        queue.name = "\(Log.subsystem).clipboard.files"
        queue.maxConcurrentOperationCount = Self.most
        queue.qualityOfService = .userInitiated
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
        await withCheckedContinuation { continuation in
            let isFirst = waiting.withLock { waiting in
                waiting[bookmark, default: []].append(continuation)
                return waiting[bookmark]?.count == 1
            }
            guard isFirst else { return }
            queue.addOperation { [self] in
                let file = find(bookmark)
                let all = waiting.withLock { $0.removeValue(forKey: bookmark) ?? [] }
                for one in all { one.resume(returning: file) }
            }
        }
    }
}
