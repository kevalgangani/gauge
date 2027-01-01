import Foundation
import os

/// What is known about the files of an item, in their order.
struct FoundFiles: Equatable, Sendable {
    enum File: Equatable, Sendable {
        case there(URL)
        case gone
        /// Its disk hasn't answered.
        case unknown
    }

    var files: [File] = []

    /// Where those are that are there.
    var urls: [URL] { files.compactMap { if case .there(let url) = $0 { url } else { nil } } }
    /// Whether some of them may be there or not.
    var isOpen: Bool { files.contains(.unknown) }
    /// Whether none of them is there, for certain.
    var isGone: Bool { !isOpen && urls.isEmpty }
}

extension FoundFiles {
    /// All of them, with nil for one that is gone.
    init(_ urls: [URL?]) { files = urls.map { $0.map(File.there) ?? .gone } }
}

/// Tells how far the search for some files is, from any thread and while it goes on.
final class FileWatch: Sendable {
    private struct State {
        /// What was found, by the place of the file.
        var found: [Int: FoundFiles.File] = [:]
        /// The disk of each file. Before it is known, there is one without a name.
        var disks = [""]
        /// How often each disk has answered whoever asked it.
        var answers: @Sendable () -> [String: Int] = { [:] }
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Notes that files on `disks` are being looked for.
    func begin(on disks: [String], answers: @escaping @Sendable () -> [String: Int]) {
        state.withLock { ($0.disks, $0.answers) = (disks, answers) }
    }

    func found(_ file: URL?, at place: Int) {
        state.withLock { $0.found[place] = file.map(FoundFiles.File.there) ?? .gone }
    }

    /// What is known of `count` files.
    func known(of count: Int) -> FoundFiles {
        state.withLock { state in FoundFiles(files: (0..<count).map { state.found[$0] ?? .unknown }) }
    }

    /// For each disk that still has to tell of a file here, how often it has answered. It can have had other files to
    /// look for first, and is no less alive for that.
    var answers: [String: Int] {
        let state = state.withLock { $0 }
        let answers = state.answers()
        let left = state.disks.indices.filter { state.found[$0] == nil }.map { state.disks[$0] }
        return Dictionary(left.map { ($0, answers[$0] ?? 0) }) { first, _ in first }
    }
}
