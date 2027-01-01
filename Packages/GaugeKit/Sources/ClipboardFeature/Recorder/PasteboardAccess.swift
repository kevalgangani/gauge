import AppKit

/// Whether macOS lets Gauge read what other apps copy.
enum PasteboardAccess: Equatable, Sendable {
    /// Gauge reads without a question.
    case allowed
    /// macOS hasn't asked the user yet. It does at the first reading.
    case notAsked
    /// macOS asks at every reading, and allows only that one.
    case asks
    /// Nothing can be read.
    case denied

    /// What macOS says of `board`. Nothing is read for it.
    @MainActor init(to board: NSPasteboard) {
        // Before, every app may read.
        guard #available(macOS 15.4, *) else {
            self = .allowed
            return
        }
        self.init(board.accessBehavior)
    }

    @available(macOS 15.4, *)
    init(_ behavior: NSPasteboard.AccessBehavior) {
        self =
            switch behavior {
            case .alwaysAllow: .allowed
            case .default: .notAsked
            case .ask: .asks
            case .alwaysDeny: .denied
            // Reading could raise a question at every copy.
            @unknown default: .asks
            }
    }
}
