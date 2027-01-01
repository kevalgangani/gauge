import GaugeUI
import SwiftUI

/// What the screen says for a moment when chosen items couldn't be pasted.
enum ClipboardNotice: Equatable {
    /// They are on the clipboard, and the rest is up to the user.
    case copied
    /// Several items that don't go on the clipboard together, and Gauge may not press keys.
    case needsAccessibility
    /// Several such items, and something else prevents it, such as a password field.
    case notTogether
    /// The files were deleted, or are on a disk that isn't there.
    case filesGone
    /// The disk with the files is there and doesn't answer, as a share whose server is away.
    case diskIsSilent
    /// The same of only some of several items. The others were pasted.
    case filesLeftOut
    /// The clipboard didn't take it.
    case failed

    /// How long it stays before fading, in seconds.
    var duration: TimeInterval {
        switch self {
        case .copied, .failed, .filesGone, .diskIsSilent: 2.5
        case .needsAccessibility, .notTogether, .filesLeftOut: 4
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .copied: LocalizedStringResource("Copied. Press ⌘V to paste.", bundle: .clipboardFeature)
        case .needsAccessibility:
            LocalizedStringResource("Gauge can't paste these together yet", bundle: .clipboardFeature)
        case .notTogether:
            LocalizedStringResource("These can't be pasted together right now", bundle: .clipboardFeature)
        case .filesGone: LocalizedStringResource("The files can't be found", bundle: .clipboardFeature)
        case .diskIsSilent:
            LocalizedStringResource("The disk with these files doesn't respond", bundle: .clipboardFeature)
        case .filesLeftOut: LocalizedStringResource("Some files were left out", bundle: .clipboardFeature)
        case .failed: LocalizedStringResource("That couldn't be copied", bundle: .clipboardFeature)
        }
    }

    var detail: LocalizedStringResource? {
        switch self {
        case .needsAccessibility:
            LocalizedStringResource(
                "Allow it in System Settings, under \(AccessibilityList.name).", bundle: .clipboardFeature)
        case .notTogether: LocalizedStringResource("Paste them one at a time.", bundle: .clipboardFeature)
        case .filesLeftOut: LocalizedStringResource("Their disk doesn't respond.", bundle: .clipboardFeature)
        case .copied, .failed, .filesGone, .diskIsSilent: nil
        }
    }

    var symbolName: String {
        switch self {
        case .copied: "checkmark"
        case .needsAccessibility: "lock"
        case .notTogether, .failed, .filesGone, .diskIsSilent, .filesLeftOut: "exclamationmark.triangle"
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
