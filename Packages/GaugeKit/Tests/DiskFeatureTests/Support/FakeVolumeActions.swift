import SystemKit
import os

/// Records what would be ejected, disconnected or mounted, and answers with scripted failures
/// in order, then with success. It never touches a disk.
final class FakeVolumeActions: VolumeActing {
    /// One recorded call.
    enum Call: Equatable, Sendable {
        case eject(String)
        case unmount(String)
        case mount(String)
    }

    private let recorded = OSAllocatedUnfairLock<[Call]>(initialState: [])
    private let script: OSAllocatedUnfairLock<[VolumeActionError?]>
    private let gate: AsyncStream<Void>?

    /// - Parameters:
    ///   - results: What each call answers, in order; nil for success, like every later call.
    ///   - gate: Held by every call until it yields or finishes, so a test can look at the
    ///     state while macOS is working.
    init(_ results: [VolumeActionError?] = [], gate: AsyncStream<Void>? = nil) {
        script = OSAllocatedUnfairLock(initialState: results)
        self.gate = gate
    }

    /// Every call so far.
    var calls: [Call] { recorded.withLock { $0 } }

    func unmount(mountPoint: String, ejectingDisk: Bool) async throws(VolumeActionError) {
        try await answer(ejectingDisk ? .eject(mountPoint) : .unmount(mountPoint))
    }

    func mount(bsdName: String) async throws(VolumeActionError) {
        try await answer(.mount(bsdName))
    }

    private func answer(_ call: Call) async throws(VolumeActionError) {
        recorded.withLock { $0.append(call) }
        if let gate { for await _ in gate { break } }
        let failure = script.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        if let failure { throw failure }
    }
}
