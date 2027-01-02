import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins how long copied files are waited for.
@MainActor
@Suite struct FileLookupTests {
    private let mac = MadeUpMac()
    private let disks = MadeUpDisks()
    private let lookup: FileLookup
    private let share = MadeUpDisks.share

    init() {
        mac.passesDiskTime = true
        lookup = FileLookup(mac: mac.mac)
        lookup.find = disks.find
        // Real threads look for them, which the made-up time doesn't wait for.
        mac.whileWaiting = { [disks] _ in await disks.begin() }
    }

    private struct Looked {
        let files: FoundFiles?
        /// When the user was told to wait, and not to any more.
        let told: [Bool]
        let time: Duration
    }

    /// Looks for the files of one item.
    private func look(
        for item: Copied, as id: Int64 = 1, isWanted: (Bool) -> Bool = { _ in true }
    ) async -> Looked {
        let began = mac.time
        var told: [Bool] = []
        let found = await lookup.files(of: [id: item], isWanted: { isWanted($1) }, onSlow: { told.append($0) })
        return Looked(files: found[id], told: told, time: began.duration(to: mac.time))
    }

    /// Has the disk tell of this many files in each step, until there are no more.
    private func answer(_ counts: [Int], on disk: String = MadeUpDisks.share) {
        var left = counts
        mac.whileWaiting = { [disks] _ in
            await disks.begin()
            if !left.isEmpty { await disks.answer(left.removeFirst(), on: disk) }
        }
    }

    // MARK: Waiting

    /// Waiting for a copy has used up the time already. A notice would only flash for files that are found at once.
    @Test func whatIsFoundAtOnceIsNeverSaidToTakeLong() async {
        defer { disks.letGo() }
        let clock = PressClock()
        clock.addSearch(FileLookup.quietTime)
        mac.whileWaiting = { [lookup] _ in _ = await waitUntil { lookup.isIdle } }
        var told: [Bool] = []
        for id in Int64(1)...3 {
            let item = MadeUpDisks.item(1)
            disks.allow(1, on: share)
            let found = await lookup.files(
                of: [id: item], clock: clock, isWanted: { _, isTold in !isTold }, onSlow: { told.append($0) })
            #expect(found[id]?.urls.count == 1)
        }
        #expect(told.isEmpty)
    }

    /// 20 ms for each file, which is 3 s for all.
    @Test func aSlowDiskThatGoesOnAnsweringIsWaitedFor() async {
        defer { disks.letGo() }
        disks.lose("\(share)/a 7.txt")
        answer(Array(repeating: 12, count: 12) + [6])
        let looked = await look(for: MadeUpDisks.item(150))
        let (files, told, time) = (looked.files, looked.told, looked.time)
        #expect(files?.files.count == 150 && files?.urls.count == 149 && files?.files[6] == .gone)
        #expect(time >= .seconds(3) && time < .seconds(5))
        #expect(told == [true, false])
        #expect(disks.asked.count == 150 && !disks.wasOnMainThread)
    }

    @Test func aDeadDiskIsGivenUp() async {
        defer { disks.letGo() }
        let looked = await look(for: MadeUpDisks.item(150))
        let (files, told, time) = (looked.files, looked.told, looked.time)
        #expect(files == FoundFiles(files: Array(repeating: .unknown, count: 150)))
        #expect(time == .seconds(2) && told == [true, false] && disks.asked.count == 1)
    }

    /// What it told of until then is still known.
    @Test func itsTimeCountsFromItsLastAnswer() async {
        defer { disks.letGo() }
        disks.lose("\(share)/a 2.txt")
        answer([1, 0, 0, 0, 0, 1, 1])
        let looked = await look(for: MadeUpDisks.item(5))
        let (files, time) = (looked.files, looked.time)
        #expect(files?.files.filter { $0 == .unknown }.count == 2 && files?.urls.count == 2)
        #expect(files?.isOpen == true && files?.files.contains(.gone) == true)
        #expect(time == .milliseconds(7 * 250 + 2_000))
    }

    /// It is busy with them, and not dead.
    @Test func answersAboutOtherFilesCountToo() async {
        defer { disks.letGo() }
        let first = Task { await look(for: MadeUpDisks.item(20), as: 2) }
        #expect(await waitUntil { disks.asked.count == 1 })
        var steps = 0
        mac.whileWaiting = { [disks] _ in
            steps += 1
            // One each second, and then all that is left.
            if steps.isMultiple(of: 4) { await disks.answer(steps < 40 ? 1 : 12) }
        }
        let second = await look(for: MadeUpDisks.item(1, "b"))
        #expect(second.files?.urls.count == 1 && second.time > .seconds(2))
        #expect(await first.value.files?.urls.count == 20)
    }

    /// Nothing can be pasted without them anyway.
    @Test func oneDeadDiskOfTwoEndsTheWait() async {
        defer { disks.letGo() }
        answer(Array(repeating: 1, count: 20), on: MadeUpDisks.other)
        let paths = ["\(share)/a.txt"] + (1...40).map { "\(MadeUpDisks.other)/\($0).txt" }
        let looked = await look(for: MadeUpDisks.item(paths))
        let (files, time) = (looked.files, looked.time)
        #expect(files?.isOpen == true && files?.files.first == .unknown && files?.urls.count == 8)
        #expect(time == .seconds(2))
    }

    @Test func aQuickDiskNeedsNoNotice() async {
        disks.letGo()
        mac.passesDiskTime = false
        let looked = await look(for: MadeUpDisks.item(3))
        let (files, told, time) = (looked.files, looked.told, looked.time)
        #expect(files?.urls.count == 3 && told.isEmpty && time == .zero)
    }

    // MARK: Asking again

    @Test func askingAgainJoinsTheSearch() async {
        defer { disks.letGo() }
        #expect(await look(for: MadeUpDisks.item(3)).files?.isOpen == true)
        // At once, as it has said nothing since.
        let again = await look(for: MadeUpDisks.item(3))
        #expect(again.files?.isOpen == true && again.time == .zero && again.told.isEmpty)
        await disks.answer(1)
        // Now it is waited for.
        answer([1, 1])
        let last = await look(for: MadeUpDisks.item(3))
        #expect(last.files?.urls.count == 3)
        #expect(disks.searches == 1 && disks.asked.count == 3)
    }

    /// Or the keys that are held at the end of a long search would begin another one.
    @Test func aSlowSearchIsKeptForAWhile() async {
        defer { disks.letGo() }
        answer([0, 0, 2])
        #expect(await look(for: MadeUpDisks.item(2)).files?.urls.count == 2)
        #expect(await look(for: MadeUpDisks.item(2)).files?.urls.count == 2)
        #expect(disks.searches == 1)
        lookup.forget()
        answer([2])
        #expect(await look(for: MadeUpDisks.item(2)).files?.urls.count == 2)
        // That one was quick, and files can go meanwhile.
        answer([2])
        #expect(await look(for: MadeUpDisks.item(2)).files?.urls.count == 2)
        #expect(disks.searches == 3)
    }

    @Test func whatIsNotWantedAnyMoreIsLeft() async {
        defer { disks.letGo() }
        var isWanted = true
        mac.passesDiskTime = false
        let looking = Task { await look(for: MadeUpDisks.item(2), isWanted: { _ in isWanted }) }
        #expect(await waitUntil { disks.asked.count == 1 })
        isWanted = false
        lookup.wake()
        #expect(await looking.value.files == nil)
        let canceled = Task { await look(for: MadeUpDisks.item(2)) }
        canceled.cancel()
        #expect(await canceled.value.files == nil)
    }

    /// Their disk has time for the next ones then. One that was given up may still be there, for as long as its item.
    @Test(arguments: [true, false]) func whatNobodyWaitsForKeepsNoDiskBusy(isGivenUp: Bool) async {
        defer { disks.letGo() }
        if isGivenUp {
            #expect(await look(for: MadeUpDisks.item(150)).files?.isOpen == true)
            lookup.keep(only: [1])
            #expect(await look(for: MadeUpDisks.item(150)).time == .zero && disks.searches == 1)
            lookup.keep(only: [2])
        } else {
            answer([1, 1, 1])
            var looks = 0
            let looked = await look(for: MadeUpDisks.item(150)) { _ in
                looks += 1
                return looks < 4
            }
            #expect(looked.files == nil)
        }
        let before = disks.asked.count
        answer([2])
        let looked = await look(for: MadeUpDisks.item(1, "b"), as: 2)
        #expect(looked.files?.urls.count == 1 && disks.asked.count == before + 1)
    }

    /// For the rows of the queue.
    @Test func aLateAnswerIsToldToo() async {
        defer { disks.letGo() }
        var told: [Int64: FoundFiles] = [:]
        lookup.onFound = { told[$0] = $1 }
        _ = await look(for: MadeUpDisks.item(2))
        #expect(told.isEmpty)
        disks.letGo()
        #expect(await waitUntil { told[1]?.urls.count == 2 })
    }
}
