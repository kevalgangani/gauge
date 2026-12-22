import CoreAudio
import Foundation
import Testing

@testable import SystemKit

/// Needs a real Core Audio service, so it is skipped with the other hardware tests.
@Suite(.serialized, .enabled(if: !skipHardware)) @MainActor
struct AudioListenerTests {
    @Test func aCancelledListenerIsNotCalledAgain() async throws {
        var kept = 0
        var cancelled = 0
        let keptToken = listenForDevices { kept += 1 }
        let cancelledToken = listenForDevices { cancelled += 1 }
        defer { keptToken.cancel() }

        try await changeTheDeviceList()
        #expect(kept > 0)
        #expect(cancelled > 0)

        cancelledToken.cancel()
        kept = 0
        cancelled = 0
        try await changeTheDeviceList()
        #expect(kept > 0)
        #expect(cancelled == 0)
    }

    private func listenForDevices(_ onChange: @escaping @MainActor () -> Void) -> AudioListenerToken {
        AudioHardware.listen(
            AudioHardware.system, kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal
        ) { MainActor.assumeIsolated { onChange() } }
    }

    /// Adds and removes an empty device only this process sees, and lets the news arrive.
    private func changeTheDeviceList() async throws {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Gauge listener test",
            kAudioAggregateDeviceUIDKey: "io.github.gauge.test.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        try #require(AudioHardwareCreateAggregateDevice(description as CFDictionary, &device) == noErr)
        try await Task.sleep(for: .milliseconds(500))
        AudioHardwareDestroyAggregateDevice(device)
        try await Task.sleep(for: .milliseconds(500))
    }
}
