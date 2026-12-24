import Foundation

/// The order of things with a name: as Finder sorts them, "Disk 2" before "Disk 10", and by id where two
/// have the same name, so they don't change places from one reading to the next.
public enum NameOrder {
    /// Whether `lhs` stands before `rhs`.
    public static func isBefore(_ lhs: (name: String, id: String), _ rhs: (name: String, id: String)) -> Bool {
        let order = lhs.name.localizedStandardCompare(rhs.name)
        return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }
}

extension Sequence {
    /// The elements in the order of their names; see ``NameOrder``.
    public func sortedByName(_ name: (Element) -> String, id: (Element) -> String) -> [Element] {
        sorted { NameOrder.isBefore((name($0), id($0)), (name($1), id($1))) }
    }
}
