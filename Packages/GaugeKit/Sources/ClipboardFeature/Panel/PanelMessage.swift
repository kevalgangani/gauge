import SwiftUI

/// What the panel says in place of the cards, or in the line below them.
@MainActor
enum PanelMessage: Equatable {
    case nothingCopied, nothingPinned, emptyCollection, noMatches
    /// The user paused the saving.
    case paused
    /// macOS hasn't asked yet whether Gauge may read what is copied; and it was to, and didn't.
    case notAsked, notAskedYet
    /// macOS doesn't allow it.
    case noAccess
    case cannotSave
    /// The user wanted the history cleared, and all or a part of it is still there.
    case notCleared(ClearingFailure)
    /// The list couldn't be read.
    case cannotLoad
    /// What the user wanted last wasn't done.
    case failed
    /// The editor would take too long with it.
    case tooLong
    /// Why a link has no new preview, which the user asked for.
    case skippedLink, noPreview

    /// Why nothing is saved now; nil when all is well, or the tool is off.
    private static func forSaving(_ recorder: Recorder) -> Self? {
        switch recorder.status {
        case .off, .saving: nil
        case .paused: .paused
        case .needsAccess(.notAsked): recorder.hasAsked ? .notAskedYet : .notAsked
        case .needsAccess: .noAccess
        case .cannotSave: .cannotSave
        }
    }

    /// Why no card is there.
    static func forEmptyList(of model: PanelModel) -> Self {
        if model.problem == .loading { return .cannotLoad }
        if !model.search.allSatisfy(\.isWhitespace) || model.kind != nil { return .noMatches }
        switch model.filter {
        case .all: return forSaving(model.recorder) ?? .nothingCopied
        case .pinned: return .nothingPinned
        case .collection: return .emptyCollection
        }
    }

    /// What stands in place of the cards; nil when there are some, or nobody knows yet.
    static func above(in model: PanelModel) -> Self? {
        model.isOpen && model.hasLoaded && model.clips.isEmpty ? forEmptyList(of: model) : nil
    }

    private static func forProblem(_ problem: PanelProblem) -> Self {
        switch problem {
        case .loading: .cannotLoad
        case .action: .failed
        case .tooLong: .tooLong
        case .skippedLink: .skippedLink
        case .noPreview: .noPreview
        }
    }

    /// All that is to be said now, and the worst first. What was just done comes before that copies are lost, and that
    /// before that something wasn't cleared: whoever clears the history relies on it. Why else nothing is saved comes
    /// last: the user paused it, or has yet to allow it.
    static func all(of model: PanelModel) -> [Self] {
        let (recorder, saving) = (model.recorder, forSaving(model.recorder))
        let messages = [
            model.problem.map(forProblem), saving == .cannotSave ? saving : nil,
            recorder.hidesFailedClearing ? nil : recorder.failedClearing.map(Self.notCleared), saving,
        ]
        return messages.compactMap(\.self)
    }

    /// What the line below says; nil when there is nothing, or it is said above already.
    static func forLine(of model: PanelModel) -> Self? {
        let above = model.clips.isEmpty ? forEmptyList(of: model) : nil
        return all(of: model).first { $0 != above }
    }

    private static let didNotWork = LocalizedStringResource("That didn't work", bundle: .clipboardFeature)

    var title: LocalizedStringResource {
        switch self {
        case .nothingCopied: LocalizedStringResource("Nothing copied yet", bundle: .clipboardFeature)
        case .nothingPinned: LocalizedStringResource("Nothing pinned", bundle: .clipboardFeature)
        case .emptyCollection: LocalizedStringResource("This collection is empty", bundle: .clipboardFeature)
        case .noMatches: LocalizedStringResource("No matches", bundle: .clipboardFeature)
        case .paused: LocalizedStringResource("Saving is paused", bundle: .clipboardFeature)
        case .notAsked, .notAskedYet, .noAccess:
            LocalizedStringResource("Not saving yet", bundle: .clipboardFeature)
        case .cannotSave: LocalizedStringResource("New items aren't being saved", bundle: .clipboardFeature)
        case .notCleared(let failure): ClipboardNotice.notCleared(failure).title
        case .cannotLoad: LocalizedStringResource("The history can't be read", bundle: .clipboardFeature)
        case .failed: Self.didNotWork
        case .tooLong: LocalizedStringResource("This text is too long to edit here.", bundle: .clipboardFeature)
        case .skippedLink: PanelProblem.skippedLink.previewText ?? Self.didNotWork
        case .noPreview: PanelProblem.noPreview.previewText ?? Self.didNotWork
        }
    }

    /// The picture over it in an empty list.
    var symbol: String {
        switch self {
        case .nothingCopied: "clipboard"
        case .nothingPinned: "pin"
        case .emptyCollection: "folder"
        case .noMatches: "magnifyingglass"
        case .paused: "pause.circle"
        case .notAsked, .notAskedYet, .noAccess: "lock"
        case .cannotSave, .notCleared, .cannotLoad, .failed, .tooLong, .skippedLink, .noPreview:
            "exclamationmark.triangle"
        }
    }

    /// More about it; nil when ``button`` says enough.
    var detail: LocalizedStringResource? {
        switch self {
        case .nothingCopied:
            LocalizedStringResource("Copy something in any app and it appears here.", bundle: .clipboardFeature)
        case .nothingPinned:
            LocalizedStringResource("Pin an item to keep it until you delete it.", bundle: .clipboardFeature)
        case .emptyCollection:
            LocalizedStringResource("Right-click an item in History to move it here.", bundle: .clipboardFeature)
        case .noMatches:
            LocalizedStringResource("Try another word or show everything.", bundle: .clipboardFeature)
        case .paused:
            LocalizedStringResource("What you copy is kept again once you resume.", bundle: .clipboardFeature)
        case .notAsked:
            LocalizedStringResource(
                """
                macOS will ask whether Gauge may read what you copy. Then choose **Allow** for Gauge in System \
                Settings.
                """,
                bundle: .clipboardFeature)
        case .notAskedYet:
            LocalizedStringResource(
                "macOS hasn't asked yet. Copy something in any app, and it will.", bundle: .clipboardFeature)
        case .noAccess:
            LocalizedStringResource(
                "Choose **Allow** for Gauge under Paste from Other Apps. Until then, nothing is saved.",
                bundle: .clipboardFeature)
        case .cannotSave:
            LocalizedStringResource(
                "Gauge can't write its history, as on a full disk. It tries again each time you copy.",
                bundle: .clipboardFeature)
        case .notCleared(let failure): ClipboardNotice.notCleared(failure).detail
        case .cannotLoad, .tooLong, .skippedLink, .noPreview: nil
        case .failed: LocalizedStringResource("Try again.", bundle: .clipboardFeature)
        }
    }

    /// Whether the line below says ``detail`` too if there is room, as ``title`` alone doesn't say what to do.
    var showsDetailInLine: Bool { if case .notCleared = self { true } else { false } }

    /// Whether the user can put the line away. Nothing else ends it but clearing the history again.
    var canBeHidden: Bool { if case .notCleared = self { true } else { false } }

    /// The button that helps; nil for none.
    var button: LocalizedStringResource? {
        switch self {
        case .nothingPinned, .emptyCollection: LocalizedStringResource("Show History", bundle: .clipboardFeature)
        case .noMatches: LocalizedStringResource("Show All", bundle: .clipboardFeature)
        case .paused: LocalizedStringResource("Resume Saving", bundle: .clipboardFeature)
        case .notAsked: LocalizedStringResource("Continue", bundle: .clipboardFeature)
        case .noAccess: LocalizedStringResource("Open System Settings", bundle: .clipboardFeature)
        case .cannotLoad: LocalizedStringResource("Try Again", bundle: .clipboardFeature)
        case .nothingCopied, .notAskedYet, .cannotSave, .notCleared, .failed, .tooLong, .skippedLink, .noPreview: nil
        }
    }

    /// What ``button`` does.
    func run(_ model: PanelModel) {
        switch self {
        case .nothingPinned, .emptyCollection: model.filter = .all
        case .noMatches: (model.search, model.kind, model.filter) = ("", nil, .all)
        case .paused: model.recorder.isPaused = false
        case .notAsked: model.recorder.askOnce()
        case .noAccess: model.recorder.mac.openPasteboardSettings()
        case .cannotLoad: Task { await model.retry() }
        case .nothingCopied, .notAskedYet, .cannotSave, .notCleared, .failed, .tooLong, .skippedLink, .noPreview: break
        }
    }
}
