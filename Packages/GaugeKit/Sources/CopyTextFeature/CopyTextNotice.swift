import GaugeUI
import SwiftUI

/// What the screen says for a moment about a text that was copied, or why none was.
enum CopyTextNotice: Equatable {
    case copied(String)
    /// It takes longer, as it does the first time on a Mac.
    case reading
    case nothing
    case failed
    case needsPermission

    /// How long it stays before fading, in seconds. Another one takes its place at once.
    var duration: TimeInterval {
        switch self {
        case .copied, .nothing: 1.6
        case .failed: 2.5
        case .needsPermission: 4
        case .reading: TimeInterval(TextReadingHelper.timeout.components.seconds)
        }
    }

    var title: Text {
        switch self {
        case .copied: Text("Text copied", bundle: .module)
        case .reading: Text("Reading the text…", bundle: .module)
        case .nothing: Text("No text found", bundle: .module)
        case .failed: Text("The text couldn't be read", bundle: .module)
        case .needsPermission: Text("Allow Screen Recording", bundle: .module)
        }
    }

    var detail: Text? {
        switch self {
        case .copied(let text): Text(verbatim: Self.firstLine(of: text))
        case .reading: Text("The first time, macOS needs up to a minute.", bundle: .module)
        case .needsPermission: Text("Turn on Gauge in System Settings, then try again.", bundle: .module)
        case .nothing, .failed: nil
        }
    }

    var symbolName: String {
        switch self {
        case .copied: "checkmark"
        case .reading: "hourglass"
        case .nothing: "text.magnifyingglass"
        case .failed: "exclamationmark.triangle"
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
            symbolName: notice.symbolName, title: notice.title, detail: notice.detail, accent: nil,
            // A long line is cut, so the notice always fits on the screen.
            maximumTextWidth: 300)
    }
}
