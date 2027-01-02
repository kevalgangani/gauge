import GaugeUI

/// What VoiceOver says of the line below the cards: each message once, as long as the panel is open and the message
/// holds. Another can be in the line meanwhile.
struct SpokenLine {
    /// What there is to say while the panel is open.
    struct State: Equatable {
        /// What the line says.
        let shown: PanelMessage?
        /// All that holds now.
        let all: [PanelMessage]
        /// Whether a dialog is open, which says itself what went wrong there.
        let hasDialog: Bool

        /// Nil while the panel is closed, or its list isn't there yet.
        @MainActor
        init?(of model: PanelModel) {
            guard model.isOpen, model.hasLoaded else { return nil }
            shown = PanelMessage.forLine(of: model)
            all = PanelMessage.all(of: model)
            hasDialog = model.form != nil
        }
    }

    /// What held the last time; nil when the panel wasn't open.
    private var held: [PanelMessage]?
    private var said: [Spoken] = []

    /// What is to be said now that it is `state`, if anything.
    @MainActor
    mutating func next(_ state: State?) -> Spoken? {
        guard let state else {
            (held, said) = (nil, [])
            return nil
        }
        let words = state.all.map(\.spoken)
        said = said.filter(words.contains)
        for (message, text) in zip(state.all, words) where isSaidElsewhere(message, state) { said.append(text) }
        held = state.all
        guard let shown = state.shown, case let text = shown.spoken, !said.contains(text) else { return nil }
        said.append(text)
        return text
    }

    /// A notice on the screen says that the history wasn't cleared in the moment that happens, and a dialog why it
    /// couldn't save.
    private func isSaidElsewhere(_ message: PanelMessage, _ state: State) -> Bool {
        switch message {
        case .notCleared: held.map { !$0.contains(message) } ?? false
        case .failed: state.hasDialog
        default: false
        }
    }
}

extension PanelMessage {
    /// As much of it as the line shows. What has been so for a while waits for VoiceOver, but not that copies are lost.
    var spoken: Spoken {
        let waits =
            switch self {
            case .cannotSave, .cannotLoad, .failed, .tooLong, .skippedLink, .noPreview, .noMatches: false
            case .nothingCopied, .nothingPinned, .emptyCollection, .paused, .notAsked, .notAskedYet, .noAccess,
                .notCleared:
                true
            }
        return Spoken(
            String(localized: title), showsDetailInLine ? detail.map { String(localized: $0) } : nil, waits: waits)
    }
}
