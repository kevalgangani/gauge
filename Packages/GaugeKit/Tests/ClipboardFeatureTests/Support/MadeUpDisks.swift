import Foundation
import GaugeTestSupport
import os

@testable import ClipboardFeature

/// Disks that answer when the test says so. The bookmark of a file on them is its path.
final class MadeUpDisks: Sendable {
    static let share = "/Volumes/Share"
    static let other = "/Volumes/Other"

    private struct State {
        /// How many more files each disk tells of.
        var answers: [String: Int] = [:]
        var isOver = false
        /// The files that are gone.
        var gone: Set<String> = []
        /// What was looked for, each time.
        var asked: [String] = []
        var wasOnMainThread = false
        var watches: [FileWatch] = []
    }

    private let state: OSAllocatedUnfairLock<State>
    private let finder: FileFinder

    init() {
        let state = OSAllocatedUnfairLock(initialState: State())
        self.state = state
        finder = FileFinder(
            find: { Self.file(of: $0, state) }, volume: { Self.disk(of: Self.path(of: $0)) })
    }

    var asked: [String] { state.withLock { $0.asked } }
    var wasOnMainThread: Bool { state.withLock { $0.wasOnMainThread } }
    /// How many searches began.
    var searches: Int { state.withLock { $0.watches.count } }

    /// To be given to a ``FileLookup``.
    var find: @Sendable (Copied, FileWatch) async -> [URL?] {
        { content, watch in
            self.state.withLock { $0.watches.append(watch) }
            return await self.finder.files(of: content.forms.map(\.data), telling: watch)
        }
    }

    func lose(_ path: String) { state.withLock { _ = $0.gone.insert(path) } }

    /// Lets `disk` tell of `count` more files, and waits until they are known. There have to be as many.
    @MainActor func answer(_ count: Int, on disk: String = share) async {
        let before = known
        state.withLock { $0.answers[disk, default: 0] += count }
        _ = await waitUntil { self.known >= before + count }
    }

    /// The same without waiting, for files that are looked for later.
    func allow(_ count: Int, on disk: String) { state.withLock { $0.answers[disk, default: 0] += count } }

    /// Waits until the first file is looked for.
    @MainActor func begin() async { _ = await waitUntil { !self.asked.isEmpty } }

    /// From now on all answer at once.
    func letGo() { state.withLock { $0.isOver = true } }

    /// How many files all searches know of.
    private var known: Int {
        state.withLock { $0.watches }.reduce(0) { $0 + $1.known(of: 200).files.filter { $0 != .unknown }.count }
    }

    /// `count` files on `disk`, as one item.
    static func item(_ count: Int, on disk: String = share, _ name: String = "a") -> Copied {
        item((1...count).map { "\(disk)/\(name) \($0).txt" })
    }

    static func item(_ paths: [String]) -> Copied {
        Copied(files: paths.map { (URL(filePath: $0), Data($0.utf8)) }, source: ClipSource())
    }

    private static func path(of bookmark: Data) -> String { String(data: bookmark, encoding: .utf8) ?? "" }
    private static func disk(of path: String) -> String { FileFinder.volume(ofPath: path, mounted: ["/"]) }

    private static func file(of bookmark: Data, _ state: OSAllocatedUnfairLock<State>) -> URL? {
        let path = path(of: bookmark)
        let isMain = Thread.isMainThread
        state.withLock {
            $0.asked.append(path)
            $0.wasOnMainThread = $0.wasOnMainThread || isMain
        }
        let disk = disk(of: path)
        func mayAnswer() -> Bool {
            state.withLock { state in
                if state.isOver { return true }
                guard let left = state.answers[disk], left > 0 else { return false }
                state.answers[disk] = left - 1
                return true
            }
        }
        while !mayAnswer() { usleep(500) }
        return state.withLock { $0.gone.contains(path) } ? nil : URL(filePath: path)
    }
}

extension MadeUpMac {
    /// The time a disk has passes at once from now on. In each step `disks` tell of this many files, until `counts`
    /// are through, and then `act` runs with the number of the step, from 1.
    func answer(
        _ counts: [Int], on disks: MadeUpDisks, _ act: @escaping @MainActor (Int) async -> Void = { _ in }
    ) {
        passesDiskTime = true
        var (left, step) = (counts, 0)
        whileWaiting = { duration in
            guard duration == FileLookup.step else { return }
            step += 1
            await disks.begin()
            if !left.isEmpty { await disks.answer(left.removeFirst()) }
            await act(step)
        }
    }
}
