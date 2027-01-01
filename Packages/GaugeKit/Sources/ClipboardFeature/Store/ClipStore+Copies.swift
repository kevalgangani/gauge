import Foundation

/// Saving what was copied a while ago, when the history may have been cleared since.
extension ClipStore {
    /// How often the user wanted the history cleared since Gauge started. Anyone can ask, also while the store is busy.
    nonisolated var clearingCount: Int { clearings.withLock { $0 } }

    /// The user wants the history cleared now. To be called at once, and not only when the store's turn comes, as what
    /// is copied from then on is to be saved. Returns the number of this clearing, for the call that does it.
    @discardableResult
    nonisolated func countClearing() -> Int {
        clearings.withLock { count in
            count += 1
            return count
        }
    }

    /// The same as ``save(_:size:)``, unless the history was cleared since `count` clearings had been asked for: then
    /// it does nothing and returns nil. One that is still to come finds the new item and deletes it, and after one that
    /// failed it belongs to the history like all that is left.
    func save(_ copied: Copied, size: CGSize?, ifClearedOnly count: Int) throws -> Clip? {
        lastCleared <= count ? try save(copied, size: size) : nil
    }
}
