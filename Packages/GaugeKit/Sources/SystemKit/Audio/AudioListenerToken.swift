import CoreAudio
import Foundation

/// Keeps a Core Audio property listener registered; cancelling or releasing it removes it.
///
/// It uses the C listener functions, not the block ones: Swift hands Core Audio a new block
/// each time it passes a closure, so a block listener is never found again to be removed, and
/// `AudioObjectRemovePropertyListenerBlock` still reports success.
public final class AudioListenerToken: @unchecked Sendable {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private var id: Int?
    private let lock = NSLock()

    /// Calls `handler` on the main queue whenever `address` changes on `object`.
    init(object: AudioObjectID, address: AudioObjectPropertyAddress, handler: @escaping @Sendable () -> Void) {
        self.object = object
        self.address = address
        let id = AudioListeners.shared.add(handler)
        let status = AudioObjectAddPropertyListener(
            object, &self.address, audioPropertyChanged, UnsafeMutableRawPointer(bitPattern: id))
        if status == noErr {
            self.id = id
        } else {
            AudioListeners.shared.remove(id)
        }
    }

    /// Stops listening. Cancelled on the main thread, the handler is not called again, even
    /// for a change already on its way.
    public func cancel() {
        lock.lock()
        defer { lock.unlock() }
        guard let id else { return }
        AudioObjectRemovePropertyListener(
            object, &address, audioPropertyChanged, UnsafeMutableRawPointer(bitPattern: id))
        AudioListeners.shared.remove(id)
        self.id = nil
    }

    deinit { cancel() }
}

/// The handlers of the registered listeners, by number. Core Audio is given the number and
/// not a pointer, so a call that arrives during or after a removal finds nothing instead of
/// freed memory.
private final class AudioListeners: @unchecked Sendable {
    static let shared = AudioListeners()

    private let lock = NSLock()
    private var handlers: [Int: @Sendable () -> Void] = [:]
    private var lastID = 0

    func add(_ handler: @escaping @Sendable () -> Void) -> Int {
        lock.withLock {
            lastID += 1
            handlers[lastID] = handler
            return lastID
        }
    }

    func remove(_ id: Int) {
        // Released outside the lock: a handler may own a token that cancels in turn.
        let removed = lock.withLock { handlers.removeValue(forKey: id) }
        withExtendedLifetime(removed) {}
    }

    func handler(_ id: Int) -> (@Sendable () -> Void)? { lock.withLock { handlers[id] } }
}

/// Core Audio calls this on a thread of its own.
private let audioPropertyChanged: AudioObjectPropertyListenerProc = { _, _, _, context in
    let id = Int(bitPattern: context)
    DispatchQueue.main.async { AudioListeners.shared.handler(id)?() }
    return noErr
}
