/// What one module's list of processes is read for: the views that show it, whether it stays live or
/// one list is enough, and whether that list is here.
///
/// An open dropdown keeps the list live. The picture of the dropdown in Settings reads one list and
/// keeps it, as reading costs much and the window may stay open for long.
public struct ProcessListReading: Sendable {
    private var details = DetailOpenCount()
    private var previews = DetailOpenCount()
    /// Whether the one list that is enough for the picture is here.
    public private(set) var holdsList = false

    /// Creates the state with nothing open.
    public init() {}

    /// Whether a dropdown or a picture of it shows the list.
    public var isShown: Bool { details.isOpen || previews.isOpen }
    /// Whether an open dropdown shows it.
    public var isLive: Bool { details.isOpen }
    /// Whether one list is enough: nothing but the picture shows it.
    public var readsOnce: Bool { previews.isOpen && !details.isOpen }
    /// Whether to go on reading: false once the one list the picture needs is here.
    public var needsList: Bool { !(readsOnce && holdsList) }

    /// A dropdown opened.
    public mutating func openDetail() {
        details.open()
        holdsList = false
    }

    /// A dropdown closed. True when it was the last one.
    public mutating func closeDetail() -> Bool { details.close() }

    /// A picture of the dropdown opened, which reads a list of its own.
    public mutating func openPreview() {
        previews.open()
        holdsList = false
    }

    /// A picture closed. True when it was the last one.
    public mutating func closePreview() -> Bool { previews.close() }

    /// Asks for a new list in place of the one that is here, as an option of the list changed.
    public mutating func readAgain() {
        holdsList = false
    }

    /// A list arrived.
    public mutating func received() {
        holdsList = readsOnce
    }
}
