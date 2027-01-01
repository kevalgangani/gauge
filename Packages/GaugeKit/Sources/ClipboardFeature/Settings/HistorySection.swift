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

/// How much there is, and a button that clears it once the user confirmed that. It keeps itself up to date.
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
            .disabled(summary.isClearing || !summary.hasHistory)
        } label: {
            Text("Clear history", bundle: .module)
            amount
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
            Text(
                "This deletes all items except pinned ones and those in collections. You can't undo this.",
                bundle: .module)
        }
    }

    @ViewBuilder private var amount: some View {
        if let contents = summary.contents {
            if contents.count == 0 {
                Text("No items", bundle: .module)
            } else {
                let size = contents.bytes.formatted(.byteCount(style: .file))
                Text("\(contents.count) items, \(size)", bundle: .module)
            }
        } else if summary.isUnreadable {
            Text("Gauge can't read it right now.", bundle: .module)
        }
    }

    /// The same words as in the notice on the screen.
    private static func notice(of failure: ClearingFailure) -> some View {
        let notice = ClipboardNotice.notCleared(failure)
        let title = String(localized: notice.title)
        let text = notice.detail.map { "\(title). \(String(localized: $0))" } ?? title
        return WarningLabel(Text(verbatim: text)).font(.subheadline).padding(.top, 2)
    }
}
