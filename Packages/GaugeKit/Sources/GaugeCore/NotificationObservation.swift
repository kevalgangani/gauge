import Foundation

/// A notification heard on the main queue until cancelled.
@MainActor
public final class NotificationObservation {
    private let center: NotificationCenter
    private var observer: (any NSObjectProtocol)?

    /// Calls `action` each time `name` is posted to `center`.
    public init(_ name: Notification.Name, center: NotificationCenter, action: @escaping @MainActor () -> Void) {
        self.center = center
        observer = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { action() }
        }
    }

    /// Stops listening. Does nothing the second time.
    public func cancel() {
        if let observer { center.removeObserver(observer) }
        observer = nil
    }
}
