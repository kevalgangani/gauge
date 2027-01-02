import Foundation
import os

/// What changed in the history.
enum ClipChange: Equatable, Sendable {
    /// Only the previews of these items.
    case previews(Set<Int64>)
    /// Anything.
    case any

    /// Both as one.
    func merged(with other: ClipChange) -> ClipChange {
        guard case .previews(let ids) = self, case .previews(let others) = other else { return .any }
        return .previews(ids.union(others))
    }
}

/// Tells everyone who looks that the history changed.
final class ClipAnnouncer: Sendable {
    private let listeners = OSAllocatedUnfairLock<[UUID: AsyncStream<ClipChange>.Continuation]>(initialState: [:])

    deinit {
        for listener in listeners.withLock({ $0.values }) { listener.finish() }
    }

    /// A stream with an element after each change. Those that come while nobody looks are one.
    func changes() -> AsyncStream<ClipChange> {
        let (stream, listener) = AsyncStream.makeStream(of: ClipChange.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listener.onTermination = { [weak self] _ in _ = self?.listeners.withLock { $0.removeValue(forKey: id) } }
        listeners.withLock { $0[id] = listener }
        return stream
    }

    func announce(_ change: ClipChange = .any) {
        listeners.withLock { listeners in
            for listener in listeners.values {
                // One that nobody has looked at yet makes way for both as one.
                if case .dropped(let old) = listener.yield(change) { listener.yield(old.merged(with: change)) }
            }
        }
    }
}
