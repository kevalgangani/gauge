import AppKit
import GaugeTestSupport
import Testing

/// Pins the test support itself: suites run at the same time, and each may pretend that the app is
/// active. The first to end must not take that from the others, or their clicks do nothing.
@Suite(.serialized) @MainActor struct ActiveAppTests {
    @Test func itStaysActiveUntilTheLastOneIsDone() async {
        let first = Task { await ActiveApp.pretending { try? await Task.sleep(for: .milliseconds(50)) } }
        await Task.yield()
        let isActive = await ActiveApp.pretending {
            await first.value
            return NSApplication.shared.isActive
        }
        #expect(isActive)
    }
}
