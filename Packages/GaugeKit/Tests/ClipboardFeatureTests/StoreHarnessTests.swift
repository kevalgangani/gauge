import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that a test with a fault doesn't stop the others.
@Suite struct StoreHarnessTests {
    /// Each waits for a turn, so enough of them would wait for each other.
    @Test func oneInsideAnotherFailsAtOnce() async throws {
        try await StoreHarness.run { _ in
            await #expect(throws: StoreTurns.Nested.self) { try await StoreHarness.run { _ in } }
        }
    }

    @Test func aStoreThatNobodyLetsGoGoesOn() async throws {
        try await StoreHarness.run { harness in
            harness.hold(atMost: .milliseconds(50))
            try await harness.save("a")
            #expect(try await harness.list() == ["a"])
        }
    }
}
