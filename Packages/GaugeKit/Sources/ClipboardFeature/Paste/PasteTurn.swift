import Foundation

/// Which of several actions may still put something on the clipboard: the one that was begun last wins, whichever has
/// read its items first. What another app copied since stays, unless the user pastes.
struct PasteTurn {
    let number: Int
    /// ``Paster/otherCopies`` when it was begun.
    let otherCopies: Int
    /// ``Paster/userCopies`` when it was begun.
    let userCopies: Int
}

/// What other apps copy meanwhile.
extension Paster {
    /// How long after a write of Gauge another app can write it anew. Some do so with all that is copied, as those that
    /// take the styles off.
    private static let rewriteTime: Duration = .seconds(1)

    /// A number that changes with each copy of the user, as far as that is known: without what another app makes of
    /// Gauge's own right after the write, once for each.
    var userCopies: Int {
        noteRewrite()
        return otherCopies - rewrites
    }

    /// Looks whether what Gauge wrote last was written anew. Later that can't be told from a copy of the user.
    func noteRewrite() {
        guard let last = lastWrite else { return }
        let isOver = last.time.duration(to: mac.now()) > Self.rewriteTime
        let isRewritten = mac.changeCount() != last.count
        guard isOver || isRewritten else { return }
        if !isOver { rewrites += 1 }
        lastWrite = nil
    }
}

/// The order of all that the history and the queue put on the clipboard.
extension Paster {
    /// The turn of an action that begins now, to be taken when the user asks for it.
    func takeTurn() -> PasteTurn {
        lastTurn += 1
        recorder?.noticeCopy()
        return PasteTurn(number: lastTurn, otherCopies: otherCopies, userCopies: userCopies)
    }

    /// Whether nothing from here was put on the clipboard that was begun after `turn`.
    func isNewest(_ turn: PasteTurn) -> Bool { turn.number > writtenTurn }

    /// Notes that the panel begins to paste what was chosen in `turn`, until ``endPanelPaste(_:)``.
    func beginPanelPaste(_ turn: PasteTurn) { panelPastes.insert(turn.number) }
    func endPanelPaste(_ turn: PasteTurn) { panelPastes.remove(turn.number) }

    /// Whether the panel is about to paste something that was chosen after `turn`. Closing the panel would end that.
    func yieldsToPanel(_ turn: PasteTurn) -> Bool { panelPastes.contains { $0 > turn.number } }

    /// Puts `clips` on the clipboard, unless they come too late or `isWanted` says no. Whether it did.
    func copy(
        _ clips: [Copied], plainText: Bool, in turn: PasteTurn, isWanted: () -> Bool = { true }
    ) async -> Bool {
        repeat {
            await waitForLast()
            await takeCopy()
        } while !Task.isCancelled && hasToWait
        guard isNewest(turn), turn.otherCopies == otherCopies, isWanted(),
            copy(clips, plainText: plainText) == .copied
        else { return false }
        writtenTurn = turn.number
        return true
    }

    /// Pastes `clips` as ``paste(_:plainText:into:waitingForKeys:)`` does, unless they come too late. To be called
    /// after ``waitForLast()``.
    func paste(
        _ clips: [Copied], plainText: Bool, into app: pid_t?, in turn: PasteTurn, waitingForKeys wait: KeyWait = .short,
        checks: Checks = Checks()
    ) async -> Outcome {
        guard isNewest(turn) else { return .refused }
        let written = writtenTurn
        writtenTurn = turn.number
        let outcome = await paste(
            clips, plainText: plainText, into: app, waitingForKeys: wait, checks: checks)
        // It put nothing there.
        if [.refused, .overtaken, .failed, .stopped(done: 0)].contains(outcome), writtenTurn == turn.number {
            writtenTurn = written
        }
        return outcome
    }
}
