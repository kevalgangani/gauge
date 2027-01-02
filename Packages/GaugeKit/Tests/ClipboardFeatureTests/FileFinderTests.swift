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

    /// The first byte of these bookmarks is the file, and the second its disk.
    private func finder(_ disk: Disk) -> FileFinder {
        FileFinder(find: { disk.find($0) }, volume: { "\($0.last ?? 0)" })
    }

    @MainActor @Test func aDiskIsAskedForOneFileAtATime() async {
        let disk = Disk()
        let finder = finder(disk)
        let finding = Task { await finder.files(of: [Data([0, 9]), Data([1, 9]), Data([2, 9])]) }
        #expect(await waitUntil { disk.asked.count == 1 })
        // A disk that answers isn't held up by that.
        let other = Task { await finder.files(of: [Data([3, 8])]) }
        #expect(await waitUntil { disk.asked.count == 2 })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(disk.asked.count == 2 && disk.asked.last == Data([3, 8]))
        disk.answer(4)
        #expect(await finding.value.map { $0?.path } == [nil, "/1", "/2"])
        #expect(await other.value.count == 1)
        #expect(disk.most == 2)
    }

    @MainActor @Test func aFewDisksAreAskedAtATime() async {
        let disk = Disk()
        let finder = finder(disk)
        let finding = Task { await finder.files(of: (1...6).map { Data([$0, $0]) }) }
        #expect(await waitUntil { disk.asked.count == 4 })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(disk.asked.count == 4)
        disk.answer(6)
        #expect(await finding.value.count == 6)
        #expect(disk.most == 4)
    }

    /// Also for somebody else, and as part of another item.
    @MainActor @Test func aFileIsNotLookedForTwiceAtATime() async {
        let disk = Disk()
        let finder = finder(disk)
        let first = Task { await finder.files(of: [Data([1, 1])]) }
        #expect(await waitUntil { disk.asked.count == 1 })
        let others = (0..<5).map { _ in Task { await finder.files(of: [Data([1, 1]), Data([2, 2])]) } }
        #expect(await waitUntil { disk.asked.count == 2 })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(Set(disk.asked) == [Data([1, 1]), Data([2, 2])] && disk.asked.count == 2)
        disk.answer(2)
        #expect(await first.value.map { $0?.path } == ["/1"])
        for other in others { #expect(await other.value.map { $0?.path } == ["/1", "/2"]) }
        // An answer counts only for those who waited: the file may be gone by now.
        let again = Task { await finder.files(of: [Data([1, 1])]) }
        #expect(await waitUntil { disk.asked.count == 3 })
        disk.answer(1)
        #expect(await again.value.count == 1)
    }

    /// The disk answers the next one instead.
    @MainActor @Test func filesNobodyWaitsForLeaveTheLine() async {
        let disk = Disk()
        let finder = finder(disk)
        let canceled = Task { await finder.files(of: (1...9).map { Data([$0, 9]) }) }
        #expect(await waitUntil { disk.asked.count == 1 })
        // This one waits for some of them too.
        let other = Task { await finder.files(of: [Data([1, 9]), Data([5, 9])]) }
        #expect(await waitUntil { finder.isWaited(for: Data([5, 9]), by: 2) })
        canceled.cancel()
        // It waits for no answer.
        #expect(await canceled.value == Array(repeating: nil, count: 9))
        let last = Task { await finder.files(of: [Data([20, 9])]) }
        #expect(await waitUntil { finder.isWaited(for: Data([20, 9]), by: 1) })
        disk.answer(3)
        #expect(await other.value.map { $0?.path } == ["/1", "/5"])
        #expect(await last.value.map { $0?.path } == ["/20"])
        #expect(disk.asked == [Data([1, 9]), Data([5, 9]), Data([20, 9])])
    }

    @MainActor @Test func oneThatIsCanceledBeforeItBeginsAsksNothing() async {
        let disk = Disk()
        let finder = finder(disk)
        let canceled = Task { await finder.files(of: [Data([1, 9])]) }
        canceled.cancel()
        #expect(await canceled.value == [nil] && disk.asked.isEmpty)
    }

    /// A share that came back as "Share-1" has its files still at "Share", where nothing is mounted now.
    @MainActor @Test func aDeadShareWithoutAMountHoldsNoLocalFileUp() async {
        let disks = MadeUpDisks()
        defer { disks.letGo() }
        let dead = Task { await disks.find(MadeUpDisks.item(1), FileWatch()) }
        #expect(await waitUntil { disks.asked.count == 1 })
        let local = Task { await disks.find(MadeUpDisks.item(["/Users/a.txt"]), FileWatch()) }
        #expect(await waitUntil { disks.asked.count == 2 })
        await disks.answer(1, on: "/")
        disks.letGo()
        #expect(await local.value.count == 1)
        _ = await dead.value
    }

    /// Neither the path nor the list of disks is asked of a disk.
    @Test func theDiskOfAFileIsKnownByItsPath() async throws {
        let mounted = ["/", "/System/Volumes/Data", "/Volumes/Share", "/Volumes/Share 2"]
        for (path, disk) in [
            ("/Users/a/b.txt", "/"), ("/Volumes/Share/b.txt", "/Volumes/Share"), ("/Volumes/Share", "/Volumes/Share"),
            ("/Volumes/Share 2/b.txt", "/Volumes/Share 2"), ("/Volumes/Gone/b.txt", "/Volumes/Gone"),
            ("/Volumes/Share-1", "/Volumes/Share-1"), ("/Volumes/Shared/b.txt", "/Volumes/Shared"), ("/Volumes", "/"),
            ("/Users/Volumes/b.txt", "/"),
        ] {
            #expect(FileFinder.volume(ofPath: path, mounted: mounted) == disk)
        }
        #expect(FileFinder.volume(ofPath: "/Volumes/Gone/b.txt", mounted: []) == "/Volumes/Gone")
        let bookmark = try await Clips.withFiles(["a.txt"]) { try $0[0].bookmarkData() }
        // Also once it is deleted.
        #expect(FileFinder.volume(of: bookmark).hasPrefix("/"))
        #expect(FileFinder.volume(of: Data([1])).isEmpty)
    }
}
