import CryptoKit
import Foundation

/// What Gauge wrote to the clipboard last, for as long as another app could be writing it anew. Some do so with all
/// that is copied, as those that take the styles off.
struct OwnWrite {
    /// How long after the write that is.
    static let time: Duration = .seconds(1)

    /// The change count after it.
    let count: Int
    let time: ContinuousClock.Instant
    /// Of the text, or of the paths of the files. Nothing else is kept of what was written.
    private let digest: Data

    /// Nil when it has no text and no files.
    init?(_ forms: [ClipForm], _ urls: [URL], count: Int, time: ContinuousClock.Instant) {
        guard let digest = urls.isEmpty ? Self.digest(of: forms) : Copied.digest(of: urls) else { return nil }
        (self.count, self.time, self.digest) = (count, time, digest)
    }

    /// Whether `copied` is the same text or the same files. Anything else may be a copy of the user.
    func isSame(as copied: Copied) -> Bool {
        digest == (copied.kind == .files ? copied.digest : Self.digest(of: copied.forms))
    }

    /// Whether what was noticed at `time` came too late for that.
    func isOver(at time: ContinuousClock.Instant) -> Bool { self.time.duration(to: time) > Self.time }

    private static func digest(of forms: [ClipForm]) -> Data? {
        ClipForm.text(in: forms).map { Data(SHA256.hash(data: $0)) }
    }
}

/// Telling what another app makes of Gauge's own copy from a copy of the user, by what the recorder reads anyway and
/// by its rules. What it can't or mustn't read counts as the user's.
extension Recorder {
    /// Gauge wrote this, and the change count is `count` now.
    func noteOwnWrite(_ forms: [ClipForm], _ urls: [URL], count: Int) {
        ownWrite = isWatching && access == .allowed ? OwnWrite(forms, urls, count: count, time: mac.now()) : nil
    }

    /// Looks whether `result`, which was read of `copy`, is Gauge's own.
    func noteRead(_ result: ClipReader.Result, of copy: Noted) {
        // An empty one is looked at again.
        guard let own = ownWrite, result != .nothing else { return }
        ownWrite = nil
        guard case .copied(let copied) = result, !own.isOver(at: copy.time), own.isSame(as: copied),
            mac.source(copy.front, rules) != nil
        else { return }
        rewrites.append(own.count + 1...copy.count)
    }

    /// Forgets what nobody will compare any more.
    func forgetOwnWrite() {
        guard let own = ownWrite, own.isOver(at: mac.now()), !owesCopy else { return }
        ownWrite = nil
    }

    /// How many changes of the clipboard after the one with this count are known to be no copies of the user, or may
    /// still turn out to be none.
    func rewrites(after count: Int) -> Int {
        (rewrites + [unread].compactMap { $0 }).reduce(0) {
            $0 + max(0, $1.upperBound - max($1.lowerBound, count + 1) + 1)
        }
    }

    /// The changes since Gauge's own write, while what is there now hasn't been read and may be the same.
    private var unread: ClosedRange<Int>? {
        guard let own = ownWrite, owesCopy else { return nil }
        let count = mac.changeCount()
        let copy = [savingCopy, noted].compactMap { $0 }.first { $0.count == count }
        guard count > own.count, !own.isOver(at: copy?.time ?? mac.now()) else { return nil }
        return own.count + 1...count
    }
}
