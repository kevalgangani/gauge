import GaugeUI
import SwiftUI

/// How long and how much is kept, and clearing it. While the tool is off, that is in ``KeptHistorySection``.
struct HistorySection: View {
    @Bindable var settings: ClipboardSettings
    let summary: HistorySummary?

    var body: some View {
        Section {
            SettingsPicker(selection: $settings.keepsFor) {
                ForEach(KeepTime.allCases, id: \.self) { Self.name(of: $0).tag($0) }
            } label: {
                Text("Keep items for", bundle: .module)
                Text("Pinned items and collections stay until you delete them.", bundle: .module)
            }
            SettingsPicker(selection: $settings.sizeLimit) {
                ForEach(SizeLimit.allCases, id: \.self) { limit in
                    Text(verbatim: Int64(limit.bytes).formatted(.byteCount(style: .file))).tag(limit)
                }
            } label: {
                Text("Use at most", bundle: .module)
                Text("The oldest items go first, but no pinned ones and none in collections.", bundle: .module)
            }
            Toggle(isOn: $settings.readsImages) {
                Text("Search text in images", bundle: .module)
                Text("Images are read on this Mac.", bundle: .module)
            }
            if settings.isEnabled, let summary { ClearHistoryRow(summary: summary) }
        } header: {
            Text("History", bundle: .module)
        } footer: {
            Text("Everything is kept on this Mac only.", bundle: .module).foregroundStyle(.secondary)
        }
        .disabled(!settings.isEnabled)
        .onChange(of: settings.keepsFor) { summary?.clean() }
        .onChange(of: settings.sizeLimit) { summary?.clean() }
    }

    private static func name(of time: KeepTime) -> Text {
        switch time {
        case .day: Text("1 day", bundle: .module)
        case .week: Text("1 week", bundle: .module)
        case .month: Text("1 month", bundle: .module)
        case .quarter: Text("3 months", bundle: .module)
        case .forever: Text("Forever", bundle: .module)
        }
    }
}

/// What the page says first while the tool is off and there is a history: that it is still there, and how to clear it.
struct KeptHistorySection: View {
    let summary: HistorySummary

    var body: some View {
        Section {
            ClearHistoryRow(summary: summary)
        } footer: {
            Text("Clipboard is off: nothing new is saved, and what was saved before is kept.", bundle: .module)
                .foregroundStyle(.secondary)
        }
    }
}

/// How much there is, as the limit counts it and apart from that what is kept for good, and a button that clears it
/// once the user confirmed that. It keeps itself up to date.
private struct ClearHistoryRow: View {
    let summary: HistorySummary
    @State private var isAsking = false

    var body: some View {
        LabeledContent {
            Button {
                isAsking = true
            } label: {
                Text("Clear History…", bundle: .module)
            }
            .disabled(summary.isClearing || !summary.canClear)
        } label: {
            Text("Clear history", bundle: .module)
            // Together, as the form draws each further text smaller and paler than the one before.
            if summary.contents != nil || summary.isUnreadable { VStack(alignment: .leading, spacing: 2) { amount } }
            if let failure = summary.failure { Self.notice(of: failure) }
        }
        .confirmationDialog(Text("Clear history?", bundle: .module), isPresented: $isAsking) {
            Button(role: .destructive) {
                Task { await summary.clear() }
            } label: {
                Text("Clear History", bundle: .module)
            }
            Button(role: .cancel) {
            } label: {
                Text("Cancel", bundle: .module)
            }
        } message: {
            if summary.contents?.hasNewer == true {
                Text(
                    """
                    This deletes all items except pinned ones and those in collections. It also deletes the whole \
                    history from a newer version of Gauge than this one. You can't undo this.
                    """, bundle: .module)
            } else {
                Text(
                    "This deletes all items except pinned ones and those in collections. You can't undo this.",
                    bundle: .module)
            }
        }
    }

    @ViewBuilder private var amount: some View {
        if let contents = summary.contents {
            if contents.loose.count == 0 {
                Text("No items", bundle: .module)
            } else {
                Text("\(contents.loose.count) items, \(Self.size(of: contents.loose))", bundle: .module)
            }
            if contents.kept.count > 0 {
                Text(
                    "Pinned or in collections: \(contents.kept.count) items, \(Self.size(of: contents.kept))",
                    bundle: .module)
            }
            if contents.hasNewer {
                Text("There is also a history from a newer version of Gauge than this one.", bundle: .module)
            }
        } else if summary.isUnreadable {
            Text("Gauge can't read it right now.", bundle: .module)
        }
    }

    private static func size(of amount: HistoryContents.Amount) -> String {
        amount.bytes.formatted(.byteCount(style: .file))
    }

    /// The same words as in the notice on the screen, and on two lines as there: languages end a sentence with marks
    /// of their own.
    private static func notice(of failure: ClearingFailure) -> some View {
        let notice = ClipboardNotice.notCleared(failure)
        let title = String(localized: notice.title)
        let text = notice.detail.map { "\(title)\n\(String(localized: $0))" } ?? title
        return WarningLabel(Text(verbatim: text)).font(.subheadline).padding(.top, 2)
    }
}
