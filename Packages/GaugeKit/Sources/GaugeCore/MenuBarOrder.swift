/// The order of the menu bar items, left to right, as the user arranged it in Settings.
///
/// The saved order is a list of item ids. It may name items this Mac doesn't have, and
/// miss items added later; ``arrange(_:savedOrder:)`` copes with both.
public enum MenuBarOrder {
    /// `ids` in the saved order. Ids the saved order doesn't mention follow, in their
    /// original order; saved ids not in `ids`, and repeats, are ignored.
    public static func arrange(_ ids: [String], savedOrder: [String]) -> [String] {
        arrange(ids, id: { $0 }, savedOrder: savedOrder)
    }

    /// `elements` in the saved order of their ids, as ``arrange(_:savedOrder:)`` does.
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

    /// `order` with `id` moved to where `target` is, as when a row is dragged onto
    /// another: moved down it lands after the target, moved up before it. Unchanged when
    /// either id is missing or they are the same.
    public static func moving(_ id: String, onto target: String, in order: [String]) -> [String] {
        guard id != target,
            let source = order.firstIndex(of: id),
            let destination = order.firstIndex(of: target)
        else { return order }
        var moved = order
        moved.remove(at: source)
        moved.insert(id, at: destination)
        return moved
    }

    /// `order` with `id` moved to `index`, clamped to the list. Unchanged when `id` is missing.
    public static func moving(_ id: String, to index: Int, in order: [String]) -> [String] {
        guard let source = order.firstIndex(of: id) else { return order }
        var moved = order
        moved.remove(at: source)
        moved.insert(id, at: min(max(index, 0), moved.count))
        return moved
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
