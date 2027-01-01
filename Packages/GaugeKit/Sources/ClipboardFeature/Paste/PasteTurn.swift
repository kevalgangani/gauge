import Darwin

/// Which of several actions may still put something on the clipboard: the one that was begun last wins, whichever has
/// read its items first. What another app copied since stays, unless the user pastes.
struct PasteTurn {
    let number: Int
    /// ``Paster/otherCopies`` when it was begun.
    let otherCopies: Int
}

/// The order of all that the history and the queue put on the clipboard.
extension Paster {
    /// The turn of an action that begins now, to be taken when the user asks for it.
    func takeTurn() -> PasteTurn {
        lastTurn += 1
        return PasteTurn(number: lastTurn, otherCopies: otherCopies)
    }

    /// Whether nothing from here was put on the clipboard that was begun after `turn`.
    func isNewest(_ turn: PasteTurn) -> Bool { turn.number > writtenTurn }

    /// Puts `clips` on the clipboard, unless they come too late. Whether it did.
    func copy(_ clips: [Copied], plainText: Bool, in turn: PasteTurn) async -> Bool {
        await waitForLast()
        guard isNewest(turn), turn.otherCopies == otherCopies, copy(clips, plainText: plainText) == .copied else {
            return false
        }
        writtenTurn = turn.number
        return true
    }

    /// Pastes `clips` as ``paste(_:plainText:into:)`` does, unless they come too late. ``waitForLast()`` comes before.
    func paste(_ clips: [Copied], plainText: Bool, into app: pid_t?, in turn: PasteTurn) async -> Outcome {
        guard isNewest(turn) else { return .refused }
        let written = writtenTurn
        writtenTurn = turn.number
        let outcome = await paste(clips, plainText: plainText, into: app)
        // It put nothing there.
        if [.refused, .failed].contains(outcome), writtenTurn == turn.number { writtenTurn = written }
        return outcome
    }
}
