/// Counts the views that show one module's detail.
///
/// Several can at once: the dropdowns of two of its items, one opening before the other has
/// closed, or a preview in Settings. What the module does only for its detail goes on until the
/// last of them closes.
public struct DetailOpenCount: Sendable {
    private var count = 0

    /// Creates a count with nothing open.
    public init() {}

    /// Whether any view shows the detail.
    public var isOpen: Bool { count > 0 }

    /// A view opened.
    public mutating func open() { count += 1 }

    /// A view closed. True when it was the last one, so the work for the detail can end. A close
    /// without an open does nothing and returns false.
    public mutating func close() -> Bool {
        guard count > 0 else { return false }
        count -= 1
        return count == 0
    }
}
