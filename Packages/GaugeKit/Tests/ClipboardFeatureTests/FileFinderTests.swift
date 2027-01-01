import Foundation
import GaugeTestSupport
import Testing
import os

@testable import ClipboardFeature

/// Pins how many threads a disk that doesn't answer can keep.
@Suite struct FileFinderTests {
    /// A disk that answers once it is let go.
    private final class Disk: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: (asked: [Data](), now: 0, most: 0))
        private let gate = DispatchSemaphore(value: 0)

        var asked: [Data] { state.withLock { $0.asked } }
        var most: Int { state.withLock { $0.most } }

        func find(_ bookmark: Data) -> URL? {
            state.withLock {
                $0.asked.append(bookmark)
                $0.now += 1
                $0.most = max($0.most, $0.now)
            }
            gate.wait()
            state.withLock { $0.now -= 1 }
            return bookmark.first == 0 ? nil : URL(filePath: "/\(bookmark.first ?? 0)")
        }

        func answer(_ count: Int) { for _ in 0..<count { gate.signal() } }
    }

    @MainActor @Test func atMostTwoAreLookedForAtATime() async {
        let disk = Disk()
        let finder = FileFinder { disk.find($0) }
        let bookmarks = (0..<6).map { Data([$0]) }
        let finding = Task { await finder.files(of: bookmarks) }
        #expect(await waitUntil { disk.asked.count == 2 })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(disk.asked.count == 2)
        disk.answer(6)
        #expect(await finding.value.map(\.path) == ["/1", "/2", "/3", "/4", "/5"])
        #expect(disk.most == 2 && disk.asked.count == 6)
    }

    /// Also for somebody else, and as part of another item.
    @MainActor @Test func aFileIsNotLookedForTwiceAtATime() async {
        let disk = Disk()
        let finder = FileFinder { disk.find($0) }
        let first = Task { await finder.files(of: [Data([1])]) }
        #expect(await waitUntil { disk.asked.count == 1 })
        let others = (0..<5).map { _ in Task { await finder.files(of: [Data([1]), Data([2])]) } }
        #expect(await waitUntil { disk.asked.count == 2 })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(Set(disk.asked) == [Data([1]), Data([2])] && disk.asked.count == 2)
        disk.answer(2)
        #expect(await first.value.map(\.path) == ["/1"])
        for other in others { #expect(await other.value.map(\.path) == ["/1", "/2"]) }
        // An answer counts only for those who waited: the file may be gone by now.
        let again = Task { await finder.files(of: [Data([1])]) }
        #expect(await waitUntil { disk.asked.count == 3 })
        disk.answer(1)
        #expect(await again.value.count == 1)
    }
}
