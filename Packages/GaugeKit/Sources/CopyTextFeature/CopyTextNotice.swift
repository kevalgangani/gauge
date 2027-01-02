import GaugeUI
import SwiftUI

/// What the screen says for a moment about a text or a screenshot that was copied, or why none was.
enum CopyTextNotice: Equatable {
    case copied(String)
    /// It takes longer, as it does the first time on a Mac.
    case reading
    case nothing
    case failed
    case screenshotCopied
    case screenshotFailed
    case needsPermission

    /// How long it stays before fading, in seconds. Another one takes its place at once.
    var duration: TimeInterval {
        switch self {
        case .copied, .nothing, .screenshotCopied: 1.6
        case .failed, .screenshotFailed: 2.5
        case .needsPermission: 4
        case .reading: TimeInterval(TextReadingHelper.timeout.components.seconds)
        }
    }

    var title: String {
        switch self {
        case .copied: String(localized: "Text copied", bundle: .module)
        case .reading: String(localized: "Reading the text…", bundle: .module)
        case .nothing: String(localized: "No text found", bundle: .module)
        case .failed: String(localized: "The text couldn't be read", bundle: .module)
        case .screenshotCopied: String(localized: "Screenshot copied", bundle: .module)
        case .screenshotFailed: String(localized: "The screenshot couldn't be taken", bundle: .module)
        case .needsPermission: String(localized: "Allow Screen Recording", bundle: .module)
        }
    }

    var detail: String? {
        switch self {
        case .copied(let text): Self.firstLine(of: text)
        case .reading: String(localized: "The first time, macOS needs up to a minute.", bundle: .module)
        case .needsPermission: String(localized: "Turn on Gauge in System Settings, then try again.", bundle: .module)
        case .nothing, .failed, .screenshotCopied, .screenshotFailed: nil
        }
    }

    /// Both lines, for VoiceOver, but nothing of a copied text: it can be a password, and others can be near.
    var spoken: Spoken {
        if case .copied = self { return Spoken(title) }
        return Spoken(title, detail, waits: self == .reading)
    }

    var symbolName: String {
        switch self {
        case .copied, .screenshotCopied: "checkmark"
        case .reading: "hourglass"
        case .nothing: "text.magnifyingglass"
        case .failed, .screenshotFailed: "exclamationmark.triangle"
        case .needsPermission: "lock"
        }
    }

    /// The first line with something on it.
    static func firstLine(of text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
    }
}

struct CopyTextNoticeView: View {
    let notice: CopyTextNotice

    var body: some View {
        NoticeCapsule(
            symbolName: notice.symbolName, title: Text(verbatim: notice.title),
            detail: notice.detail.map { Text(verbatim: $0) }, accent: nil,
            // A long line is cut, so the notice always fits on the screen.
            maximumTextWidth: 300)
    }
}
