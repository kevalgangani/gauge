import Foundation

/// Which of several actions may still put something on the clipboard: the one that was begun last wins, whichever has
/// read its items first. What another app copied since stays, unless the user pastes.
struct PasteTurn {
    let number: Int
    /// ``Paster/otherCopies`` when it was begun.
    let otherCopies: Int
    /// The change count of the clipboard when it was begun.
    let count: Int
    /// How long it has waited.
    let clock: PressClock
}

/// What other apps copy meanwhile.
extension Paster {
    /// Whether the user copied something after `turn` was begun, as far as that is known: what another app makes of
    /// Gauge's own copy right after the write isn't meant. What couldn't be read yet doesn't count. So it is to be
    /// asked again after ``takeCopy()``, before Gauge writes.
    func hasUserCopied(since turn: PasteTurn) -> Bool {
        // Whether it can be another app's depends on when it was noticed.
        recorder?.noticeCopy()
        return otherCopies - turn.otherCopies > (recorder?.rewrites(after: turn.count) ?? 0)
    }
}

/// The order of all that the history and the queue put on the clipboard.
extension Paster {
    /// The turn of an action that begins now, to be taken when the user asks for it.
    func takeTurn() -> PasteTurn {
        lastTurn += 1
        recorder?.noticeCopy()
        return PasteTurn(number: lastTurn, otherCopies: otherCopies, count: mac.changeCount(), clock: PressClock())
    }

    /// Whether nothing from here was put on the clipboard that was begun after `turn`.
    func isNewest(_ turn: PasteTurn) -> Bool { turn.number > writtenTurn }

    /// Notes that the panel begins to paste what was chosen in `turn`, until ``endPanelPaste(_:)``.
    func beginPanelPaste(_ turn: PasteTurn) { panelPastes.insert(turn.number) }
    func endPanelPaste(_ turn: PasteTurn) { panelPastes.remove(turn.number) }

    /// Whether the panel is about to paste something that was chosen after `turn`. Closing the panel would end that.
    func yieldsToPanel(_ turn: PasteTurn) -> Bool { panelPastes.contains { $0 > turn.number } }

    /// Puts `clips` on the clipboard, unless they come too late or `isWanted` says no. Whether it did. A notice says so
    /// when it couldn't because of copies that kept coming.
    func copy(
        _ clips: [Copied], plainText: Bool, in turn: PasteTurn, isWanted: () -> Bool = { true }
    ) async -> Bool {
        repeat {
            await waitForLast()
            guard await takeCopy(turn.clock) else {
                // Whoever doesn't want it any more knows what to say.
                if isWanted() { explain(.failed) }
                return false
            }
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
            clips, plainText: plainText, into: app, waitingForKeys: wait, checks: checks, clock: turn.clock)
        // It put nothing there.
        if [.refused, .overtaken, .failed, .stopped(done: 0)].contains(outcome), writtenTurn == turn.number {
            writtenTurn = written
        }
        return outcome
    }
}
