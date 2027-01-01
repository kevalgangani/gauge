import Foundation

/// Saving what was copied a while ago, when the history may have been cleared since.
extension ClipStore {
    /// How often the history was cleared since Gauge started. Anyone can ask, also while the store is busy.
    nonisolated var clearingCount: Int { clearings.withLock { $0 } }

    /// The user wants the history cleared now: what was copied until now isn't saved any more. To be called at once,
    /// and not only when the store's turn comes, as what is copied from then on is to be saved.
    nonisolated func countClearing() { clearings.withLock { $0 += 1 } }

    /// The same as ``save(_:size:)``, unless the history was cleared since there had been `count` clearings. Then it
    /// does nothing and returns nil. One that is asked for after this has begun finds the new item and deletes it.
    func save(_ copied: Copied, size: CGSize?, ifClearedOnly count: Int) throws -> Clip? {
        clearingCount == count ? try save(copied, size: size) : nil
    }
}
