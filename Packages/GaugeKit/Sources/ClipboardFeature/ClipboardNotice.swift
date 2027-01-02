import GaugeUI
import SwiftUI

/// What the screen says for a moment when chosen items couldn't be pasted, or the history couldn't be cleared.
enum ClipboardNotice: Equatable {
    /// They are on the clipboard, and the rest is up to the user.
    case copied
    /// The same, without some files that couldn't be found or whose disk doesn't answer.
    case copiedInPart
    /// Several items that don't go on the clipboard together, and Gauge may not press keys.
    case needsAccessibility
    /// Several such items, and something else prevents it, such as a password field.
    case notTogether
    /// Several items that don't go on the clipboard together were to be copied.
    case notCopiedTogether
    /// What was asked for would show a hidden item.
    case hidden
    /// It was asked of several items, and is only for one.
    case oneAtATime
    /// Only what has a text can be edited.
    case notEditable
    /// The files were deleted, or are on a disk that isn't there.
    case filesGone
    /// The disk with the files is there and doesn't answer, as a share whose server is away.
    case diskIsSilent
    /// The same of only some of several items. The others were pasted.
    case filesLeftOut
    /// The files are still being looked for, and nothing is pasted yet.
    case lookingForFiles
    /// A picture is still being read, and its text isn't copied yet.
    case lookingForText
    /// The user was told to wait for files, and has gone on to something else or deleted them since.
    case notPasted
    /// The same once the first of several items was pasted.
    case restNotPasted
    /// The clipboard didn't take it.
    case failed
    /// The user wanted the history cleared. As long as that is so, other places say the same.
    case notCleared(ClearingFailure)

    /// How long it stays before fading, in seconds; nil when it stays until it is taken away.
    var duration: TimeInterval? {
        switch self {
        case .copied, .notPasted, .restNotPasted, .failed, .filesGone, .diskIsSilent: 2.5
        case .copiedInPart, .needsAccessibility, .notTogether, .notCopiedTogether, .hidden, .oneAtATime, .notEditable,
            .filesLeftOut, .notCleared:
            4
        case .lookingForFiles, .lookingForText: nil
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .copied, .copiedInPart:
            LocalizedStringResource("Copied. Press ⌘V to paste.", bundle: .clipboardFeature)
        case .needsAccessibility:
            LocalizedStringResource("Gauge can't paste these together yet", bundle: .clipboardFeature)
        case .notTogether:
            LocalizedStringResource("These can't be pasted together right now", bundle: .clipboardFeature)
        case .notCopiedTogether:
            LocalizedStringResource("These can't be copied together", bundle: .clipboardFeature)
        case .hidden: LocalizedStringResource("This item is hidden", bundle: .clipboardFeature)
        case .oneAtATime:
            LocalizedStringResource("That works with one item at a time", bundle: .clipboardFeature)
        case .notEditable: LocalizedStringResource("This can't be edited", bundle: .clipboardFeature)
        case .filesGone: LocalizedStringResource("The files can't be found", bundle: .clipboardFeature)
        case .diskIsSilent:
            LocalizedStringResource("The disk with these files doesn't respond", bundle: .clipboardFeature)
        case .filesLeftOut: LocalizedStringResource("Some files were left out", bundle: .clipboardFeature)
        case .lookingForFiles: LocalizedStringResource("Looking for the files…", bundle: .clipboardFeature)
        case .lookingForText: LocalizedStringResource("Looking for the text…", bundle: .clipboardFeature)
        case .notPasted: LocalizedStringResource("Nothing was pasted", bundle: .clipboardFeature)
        case .restNotPasted: LocalizedStringResource("Some items weren't pasted", bundle: .clipboardFeature)
        case .failed: LocalizedStringResource("That couldn't be copied", bundle: .clipboardFeature)
        case .notCleared: LocalizedStringResource("Your history couldn't be cleared", bundle: .clipboardFeature)
        }
    }

    var detail: LocalizedStringResource? {
        switch self {
        case .needsAccessibility:
            LocalizedStringResource(
                "Allow it in System Settings, under \(AccessibilityList.name).", bundle: .clipboardFeature)
        case .notTogether: LocalizedStringResource("Paste them one at a time.", bundle: .clipboardFeature)
        case .filesLeftOut: LocalizedStringResource("Their disk doesn't respond.", bundle: .clipboardFeature)
        case .copiedInPart: LocalizedStringResource("Some files were left out.", bundle: .clipboardFeature)
        case .lookingForFiles: LocalizedStringResource("Their disk is slow.", bundle: .clipboardFeature)
        case .notCopiedTogether: LocalizedStringResource("Copy them one at a time.", bundle: .clipboardFeature)
        case .hidden: LocalizedStringResource("Choose Show Hidden Text first.", bundle: .clipboardFeature)
        case .oneAtATime: LocalizedStringResource("Select only that one.", bundle: .clipboardFeature)
        case .notEditable: LocalizedStringResource("Only text, links and colors can.", bundle: .clipboardFeature)
        case .notCleared(.noRoom):
            LocalizedStringResource("Make room on your disk, then clear the history again.", bundle: .clipboardFeature)
        case .notCleared(.other): LocalizedStringResource("Try again.", bundle: .clipboardFeature)
        case .copied, .notPasted, .restNotPasted, .failed, .filesGone, .diskIsSilent, .lookingForText: nil
        }
    }

    /// Both lines, for VoiceOver.
    var spoken: Spoken {
        Spoken(
            String(localized: title), detail.map { String(localized: $0) },
            waits: [.lookingForFiles, .lookingForText].contains(self))
    }

    var symbolName: String {
        switch self {
        case .copied, .copiedInPart: "checkmark"
        case .lookingForFiles, .lookingForText: "magnifyingglass"
        case .needsAccessibility: "lock"
        case .hidden: "eye.slash"
        case .notTogether, .notCopiedTogether, .oneAtATime, .notEditable, .notPasted, .restNotPasted,
            .failed, .filesGone, .diskIsSilent, .filesLeftOut, .notCleared:
            "exclamationmark.triangle"
        }
    }
}

struct ClipboardNoticeView: View {
    let notice: ClipboardNotice

    var body: some View {
        NoticeCapsule(
            symbolName: notice.symbolName, title: Text(notice.title), detail: notice.detail.map { Text($0) },
            accent: nil)
    }
}
