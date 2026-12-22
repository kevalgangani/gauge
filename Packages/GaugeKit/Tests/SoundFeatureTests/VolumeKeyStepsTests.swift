import ApplicationServices
import Foundation
import Testing

@testable import SoundFeature

/// Starting an event tap needs Accessibility permission, which CI doesn't have.
@Suite(.serialized, .enabled(if: AXIsProcessTrusted())) @MainActor
struct VolumeKeyStepsTests {
    @Test func stoppingRemovesTheTapFromTheSystem() async throws {
        let before = Self.tapsOfThisProcess()
        let keys = VolumeKeySteps()
        for _ in 0..<3 {
            try #require(keys.start())
            keys.stop()
        }
        // macOS takes a moment to forget a tap.
        let deadline = ContinuousClock.now + .seconds(2)
        while Self.tapsOfThisProcess() != before, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(Self.tapsOfThisProcess() == before)
    }

    private static func tapsOfThisProcess() -> Int {
        var count: UInt32 = 0
        CGGetEventTapList(0, nil, &count)
        var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        CGGetEventTapList(count, &taps, &count)
        return taps.prefix(Int(count)).filter { $0.tappingProcess == getpid() }.count
    }
}
