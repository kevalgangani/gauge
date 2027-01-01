import GaugeUI
import SwiftUI

/// What the screen says for a moment when a chosen item couldn't be pasted.
enum ClipboardNotice: Equatable {
    /// It is on the clipboard, and the rest is up to the user.
    case copied
    /// Several items that don't go on the clipboard together, and Gauge may not press keys.
    case needsAccessibility

    /// How long it stays before fading, in seconds.
    var duration: TimeInterval {
        switch self {
        case .copied: 2.5
        case .needsAccessibility: 4
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .copied: LocalizedStringResource("Copied. Press ⌘V to paste.", bundle: .clipboardFeature)
        case .needsAccessibility:
            LocalizedStringResource(
                "Allow \(AccessibilityList.name) to paste these together", bundle: .clipboardFeature)
        }
    }

    var symbolName: String {
        switch self {
        case .copied: "checkmark"
        case .needsAccessibility: "lock"
        }
    }
}

struct ClipboardNoticeView: View {
    let notice: ClipboardNotice

    var body: some View {
        NoticeCapsule(symbolName: notice.symbolName, title: Text(notice.title), detail: nil, accent: nil)
    }
}
