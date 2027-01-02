import GaugeUI

/// What VoiceOver says of the line below the cards, and of what stands in their place: each message once, as long as
/// the panel is open and the message holds. Another can be in the line meanwhile.
struct SpokenLine {
    /// What there is to say while the panel is open.
    struct State: Equatable {
        /// What the line says.
        let shown: PanelMessage?
        /// What stands in place of the cards.
        let above: PanelMessage?
        /// All that holds now.
        let all: [PanelMessage]
        /// Whether a dialog is open, which says itself what went wrong there.
        let hasDialog: Bool
        /// How often something went wrong that the user did.
        let failures: Int
        /// The words in the search field.
        let search: String

        /// Nil while the panel is closed, or its list isn't there yet.
        @MainActor
        init?(of model: PanelModel) {
            guard model.isOpen, model.hasLoaded else { return nil }
            shown = PanelMessage.forLine(of: model)
            all = PanelMessage.all(of: model)
            above = PanelMessage.above(in: model)
            hasDialog = model.form != nil
            failures = model.failures
            search = model.search
        }
    }

    /// What held the last time; nil when the panel wasn't open.
    private var held: [PanelMessage]?
    private var failures = 0
    private var search = ""
    private var said: [Spoken] = []

    /// What is to be said now that it is `state`, if anything.
    @MainActor
    mutating func next(_ state: State?) -> Spoken? {
        guard let state else {
            (held, said) = (nil, [])
            return nil
        }
        let words = state.all.map(\.spoken)
        let holding = words + [state.above?.spoken].compactMap(\.self)
        said = said.filter(holding.contains)
        // What just went wrong is first.
        if state.failures != failures, let first = state.all.first, first.isOfOneAction {
            said = said.filter { $0 != first.spoken }
        }
        failures = state.failures
        // Another search that finds nothing is news, though the list was empty all the while.
        if state.search != search { said = said.filter { $0 != PanelMessage.noMatches.spoken } }
        search = state.search
        for (message, text) in zip(state.all, words) where isSaidElsewhere(message, state) { said.append(text) }
        held = state.all
        return state.shown.flatMap { say($0) }
    }

    /// The same for what stands in place of the cards, once it is sure.
    @MainActor
    mutating func nextAbove(_ state: State?) -> Spoken? { state?.above.flatMap { say($0) } }

    @MainActor
    private mutating func say(_ message: PanelMessage) -> Spoken? {
        let words = message.spoken
        guard !said.contains(words) else { return nil }
        said.append(words)
        return words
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
    /// Whether it can say what came of something the user did, who can do that again.
    fileprivate var isOfOneAction: Bool {
        [.cannotLoad, .failed, .tooLong, .skippedLink, .noPreview].contains(self)
    }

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
