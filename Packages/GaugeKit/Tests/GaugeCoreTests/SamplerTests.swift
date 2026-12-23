import GaugeTestSupport
import Testing

@testable import GaugeCore

@Suite @MainActor struct SamplerTests {
    @Test func firesImmediatelyAndRepeatedly() async {
        let s = Sampler(interval: .milliseconds(50))
        var n = 0
        let sub = s.subscribe { n += 1 }
        s.start()
        // Polls instead of sleeping a fixed 250 ms: a busy CI machine can fall behind.
        #expect(await waitUntil { n >= 3 })
        s.stop()
        _ = sub
    }

    @Test func cancelledSubscriptionStopsReceiving() async throws {
        let s = Sampler(interval: .milliseconds(20))
        var n = 0
        let sub = s.subscribe { n += 1 }
        s.start()
        sub.cancel()
        let snapshot = n
        try await Task.sleep(for: .milliseconds(120))
        s.stop()
        #expect(n == snapshot)
    }

    @Test func deallocatedSubscriptionStopsReceiving() async throws {
        let s = Sampler(interval: .milliseconds(20))
        var n = 0
        var sub: SamplerSubscription? = s.subscribe { n += 1 }
        s.start()
        try await Task.sleep(for: .milliseconds(60))
        sub = nil
        let snapshot = n
        try await Task.sleep(for: .milliseconds(120))
        s.stop()
        #expect(n == snapshot)
        _ = sub
    }

    @Test func droppingRunningSamplerStopsHandlers() async throws {
        var n = 0
        var s: Sampler? = Sampler(interval: .milliseconds(20))
        let sub = s?.subscribe { n += 1 }
        s?.start()
        try await Task.sleep(for: .milliseconds(60))
        s = nil
        let snapshot = n
        try await Task.sleep(for: .milliseconds(120))
        #expect(n == snapshot)
        #expect(snapshot >= 1)
        _ = sub
    }

    @Test func startIsIdempotentAndStopHalts() async throws {
        let s = Sampler(interval: .seconds(10))
        var n = 0
        let sub = s.subscribe { n += 1 }
        #expect(!s.isRunning)
        s.start()
        s.start()
        #expect(s.isRunning)
        // The immediate fire happens once, not once per `start()`.
        #expect(await waitUntil { n >= 1 })
        #expect(n == 1)
        s.stop()
        #expect(!s.isRunning)
        let snapshot = n
        try await Task.sleep(for: .milliseconds(150))
        #expect(n == snapshot)
        _ = sub
    }

    @Test func changingIntervalWhileRunningRestartsLoop() async throws {
        let s = Sampler(interval: .seconds(10))
        var n = 0
        let sub = s.subscribe { n += 1 }
        s.start()
        #expect(await waitUntil { n >= 1 })
        #expect(n == 1)
        s.interval = .milliseconds(30)
        // With the old interval the next one would take longer than this waits.
        #expect(await waitUntil { n >= 3 })
        s.stop()
        #expect(s.interval == .milliseconds(30))
        _ = sub
    }

    @Test func afterSampleHandlersRunAfterEverySampleHandler() async {
        let s = Sampler(interval: .seconds(10))
        var log: [String] = []
        let subscriptions = [
            s.subscribe { log.append("sample") },
            s.subscribe { log.append("sample") },
            s.subscribe(phase: .afterSample) { log.append("after") },
            s.subscribe { log.append("sample") },
            s.subscribe { log.append("sample") },
        ]
        s.start()
        #expect(await waitUntil { log.count == 5 })
        s.stop()
        #expect(log == ["sample", "sample", "sample", "sample", "after"])
        _ = subscriptions
    }
}
