import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins when the clipboard is read and what of it is saved.
@MainActor
@Suite struct RecorderTests {
    typealias Harness = RecorderHarness

    static let watching = MadeUpMac.Ticker(interval: 0.5, tolerance: 0.1)
    static let hourly = MadeUpMac.Ticker(interval: 3_600, tolerance: 60)

    // MARK: Watching

    @Test func nothingIsReadUntilTheCountChanges() async throws {
        try await Harness.run { harness async throws in
            for _ in 0..<3 { await harness.recorder.check() }
            #expect(harness.mac.reads.isEmpty)
            await harness.copy("a")
            await harness.recorder.check()
            #expect(harness.mac.reads.count == 1)
            #expect(try await harness.list() == ["a"])
            #expect(harness.recorder.status == .saving)
        }
    }

    @Test func whatIsThereWhenItStartsIsNotSaved() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            harness.mac.copy("before")
            harness.settings.isEnabled = true
            harness.recorder.apply()
            await harness.recorder.check()
            #expect(harness.mac.reads.isEmpty)
            await harness.copy("after")
            #expect(try await harness.list() == ["after"])
        }
    }

    /// The timer looks, and only while it has to.
    @Test func aTimerRunsOnlyWhileItIsOnAndNotPaused() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            let (mac, recorder) = (harness.mac, harness.recorder)
            #expect(mac.tickers.isEmpty && recorder.status == .off)
            harness.settings.isEnabled = true
            recorder.apply()
            recorder.apply()
            #expect(Set(mac.tickers.map(\.interval)) == [0.5, 3_600] && mac.tickers.count == 2)
            #expect(mac.tickers.contains(Self.watching) && mac.tickers.contains(Self.hourly))
            mac.copy("a")
            mac.fire(0.5)
            #expect(await waitUntil { !mac.reads.isEmpty })
            recorder.isPaused = true
            #expect(mac.tickers == [Self.hourly] && recorder.status == .paused)
            recorder.isPaused = false
            #expect(mac.tickers.contains(Self.watching) && recorder.status == .saving)
            harness.settings.isEnabled = false
            recorder.apply()
            #expect(mac.tickers.isEmpty && recorder.status == .off)
        }
    }

    /// An app may put its mark beside the text a moment later.
    @Test func itWaitsBeforeItReads() async throws {
        try await Harness.run { harness async throws in
            harness.mac.whileWaiting = { _ in
                #expect(harness.mac.reads.isEmpty)
                harness.mac.isMarked = true
            }
            await harness.copy("private")
            #expect(harness.mac.waits == [.milliseconds(100)])
            #expect(try await harness.list().isEmpty)
        }
    }

    /// Between reading and saving the store may have to be opened.
    @Test func aMarkThatComesAfterTheReadingCounts() async throws {
        try await Harness.run { harness async throws in
            harness.mac.whileReading = {
                // The reading is over by then.
                Task { harness.mac.isMarked = true }
            }
            await harness.copy("private")
            #expect(harness.mac.reads.count == 1)
            #expect(try await harness.list().isEmpty)
            harness.mac.whileReading = {}
            await harness.copy("public")
            #expect(try await harness.list() == ["public"])
        }
    }

    /// Someone may switch to another app at once.
    @Test func theAppInFrontIsTheOneWhenItWasNoticed() async throws {
        try await Harness.run { harness async throws in
            harness.mac.whileWaiting = { _ in harness.mac.app = ClipSource(bundleID: "com.example.other") }
            await harness.copy("a")
            #expect(harness.mac.reads.map(\.bundleID) == ["com.example.front"])
            let clip = try await harness.store.store.clips(.all, kind: nil, matching: "", offset: 0, limit: 1).first
            #expect(clip?.source.bundleID == "com.example.front")
        }
    }

    @Test func aChangeWhileReadingIsReadAgain() async throws {
        try await Harness.run { harness async throws in
            harness.mac.whileReading = {
                harness.mac.whileReading = {}
                harness.mac.copy("second")
            }
            await harness.copy("first")
            #expect(try await harness.list().isEmpty)
            for _ in 0..<2 { await harness.recorder.check() }
            #expect(harness.mac.reads.count == 2)
            #expect(try await harness.list() == ["second"])
        }
    }

    /// The app in front was asked for the first one only, so the second is a copy of its own.
    @Test func aChangeWhileWaitingIsNoticedAnew() async throws {
        try await Harness.run { harness async throws in
            harness.mac.whileWaiting = { _ in
                harness.mac.whileWaiting = { _ in }
                harness.mac.app = ClipSource(bundleID: "com.example.other")
                harness.mac.copy("second")
            }
            await harness.copy("first")
            #expect(harness.mac.reads.isEmpty)
            await harness.recorder.check()
            #expect(harness.mac.reads.map(\.bundleID) == ["com.example.other"])
            #expect(try await harness.list() == ["second"])
        }
    }

    @Test func aSecondLookNeverStartsDuringTheFirst() async throws {
        try await Harness.run { harness async throws in
            harness.mac.whileWaiting = { _ in
                let counts = harness.mac.counts
                await harness.recorder.check()
                #expect(harness.mac.counts == counts)
            }
            await harness.copy("a")
            #expect(harness.mac.waits.count == 1)
            #expect(harness.mac.reads.count == 1)
        }
    }

    // MARK: Off and paused

    @Test func pausedOrOffNothingIsRead() async throws {
        try await Harness.run { harness async throws in
            harness.recorder.isPaused = true
            await harness.copy("paused")
            harness.recorder.isPaused = false
            harness.settings.isEnabled = false
            harness.recorder.apply()
            await harness.copy("off")
            #expect(harness.mac.reads.isEmpty)
        }
    }

    @Test(arguments: [true, false]) func whatIsUnderWayWhenItStopsIsNotSaved(pauses: Bool) async throws {
        try await Harness.run { harness async throws in
            harness.mac.whileWaiting = { _ in
                if pauses {
                    harness.recorder.isPaused = true
                } else {
                    harness.settings.isEnabled = false
                    harness.recorder.apply()
                }
            }
            await harness.copy("a")
            #expect(harness.mac.reads.isEmpty)
        }
    }

    @Test func afterAPauseOldCopiesAreNotSaved() async throws {
        try await Harness.run { harness async throws in
            harness.recorder.isPaused = true
            await harness.copy("old")
            harness.recorder.isPaused = false
            await harness.recorder.check()
            #expect(harness.mac.reads.isEmpty)
            await harness.copy("new")
            #expect(try await harness.list() == ["new"])
        }
    }

    /// Nobody who turns it on expects it to save nothing. What was saved is still there.
    @Test func turningItOffEndsThePauseAndKeepsTheHistory() async throws {
        try await Harness.run { harness async throws in
            await harness.copy("a")
            harness.recorder.isPaused = true
            for isOn in [false, true] {
                harness.settings.isEnabled = isOn
                harness.recorder.apply()
            }
            #expect(!harness.recorder.isPaused && harness.recorder.status == .saving)
            #expect(try await harness.list() == ["a"])
        }
    }
}
