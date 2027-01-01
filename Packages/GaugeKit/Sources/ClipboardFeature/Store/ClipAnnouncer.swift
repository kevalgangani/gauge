import Foundation
import os

/// Tells everyone who looks that the history changed.
final class ClipAnnouncer: Sendable {
    private let listeners = OSAllocatedUnfairLock<[UUID: AsyncStream<Void>.Continuation]>(initialState: [:])

    deinit {
        for listener in listeners.withLock({ $0.values }) { listener.finish() }
    }

    /// A stream with an element after each change. Those that come while nobody looks are one.
    func changes() -> AsyncStream<Void> {
        let (stream, listener) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listener.onTermination = { [weak self] _ in _ = self?.listeners.withLock { $0.removeValue(forKey: id) } }
        listeners.withLock { $0[id] = listener }
        return stream
    }

    func announce() {
        for listener in listeners.withLock({ Array($0.values) }) { listener.yield() }
    }
}
