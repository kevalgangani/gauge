/// The order of a list the user arranges by dragging: the menu bar's items, a dropdown's sections, the
/// sidebar's modules, cities, sound devices and apps.
///
/// It is saved as a list of ids. A saved order may name things this Mac doesn't have, and
/// miss those added later; ``arrange(_:id:savedOrder:)`` copes with both.
public enum ListOrder {
    /// `elements` in the saved order of their ids. Those the saved order doesn't mention follow, in their
    /// original order; saved ids of none of them, and repeats, are ignored.
    public static func arrange<Element>(
        _ elements: [Element], id: (Element) -> String, savedOrder: [String]
    ) -> [Element] {
        var rank: [String: Int] = [:]
        for savedID in savedOrder where rank[savedID] == nil {
            rank[savedID] = rank.count
        }
        let unranked = rank.count
        return elements.enumerated()
            .sorted { lhs, rhs in
                let left = rank[id(lhs.element)] ?? unranked
                let right = rank[id(rhs.element)] ?? unranked
                return left == right ? lhs.offset < rhs.offset : left < right
            }
            .map(\.element)
    }

    /// `order` with `id` moved to `index`, clamped to the list. Unchanged when `id` is missing.
    public static func moving(_ id: String, to index: Int, in order: [String]) -> [String] {
        guard let source = order.firstIndex(of: id) else { return order }
        var moved = order
        moved.remove(at: source)
        moved.insert(id, at: min(max(index, 0), moved.count))
        return moved
    }

    /// `order` with `id` moved to `index` among `listed`, those that have a row now, in their order on
    /// screen. The others, such as the readings of a module that is off, keep their places. Listed ids that
    /// `order` doesn't have yet follow at the end.
    public static func moving(_ id: String, to index: Int, listed: [String], in order: [String]) -> [String] {
        let isListed = Set(listed)
        var moved = moving(id, to: index, in: listed)[...]
        let placed = order.map { isListed.contains($0) ? moved.popFirst() ?? $0 : $0 }
        return placed + moved
    }

    /// Where the row at `start` of a list lands when dragged `offset` points (down is positive):
    /// it takes a row's place once it has travelled past that row's middle, and never leaves the
    /// list. `heights` are those of all rows, in order.
    public static func dropIndex(from start: Int, offset: Double, heights: [Double]) -> Int {
        guard !heights.isEmpty else { return 0 }
        var index = min(max(start, 0), heights.count - 1)
        let step = offset < 0 ? -1 : 1
        var passed = 0.0
        while heights.indices.contains(index + step), abs(offset) > passed + heights[index + step] / 2 {
            index += step
            passed += heights[index]
        }
        return index
    }

    /// `order` with `id` placed at `index` among `siblings`, a group of ids in `order`
    /// (`id` may be one of them, or new): before the sibling then at `index`, or right after
    /// the last sibling when `index` is past the end; at the end of `order` when there is no
    /// other sibling.
    public static func placing(_ id: String, at index: Int, among siblings: [String], in order: [String]) -> [String] {
        let rest = siblings.filter { $0 != id }
        var placed = order.filter { $0 != id }
        guard let last = rest.last else { return placed + [id] }
        if index >= 0, index < rest.count, let position = placed.firstIndex(of: rest[index]) {
            placed.insert(id, at: position)
        } else if index < 0, let position = placed.firstIndex(of: rest[0]) {
            placed.insert(id, at: position)
        } else if let position = placed.firstIndex(of: last) {
            placed.insert(id, at: position + 1)
        } else {
            placed.append(id)
        }
        return placed
    }
}
