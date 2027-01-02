import GaugeUI
import SwiftUI

/// The rows of Clipboard's Collections tab, as sections for the app's form.
struct CollectionsTab: View {
    let settings: ClipboardSettings
    let summary: HistorySummary?
    @State private var edited: CollectionForm.Subject?
    /// The collection that is to be deleted, kept until its question is gone.
    @State private var deleted: ClipCollection?
    /// How many items are deleted soon after.
    @State private var lost = LostItems.counting
    @State private var isAsking = false

    private var collections: [HistoryContents.Collection] { summary?.contents?.collections ?? [] }

    var body: some View {
        Section {
            if collections.isEmpty {
                if summary?.isUnreadable == true {
                    WarningLabel(Text("Gauge can't read your collections right now.", bundle: .module))
                } else {
                    none
                }
            }
            ForEach(collections) { row($0) }
            if summary?.hasFailedToDelete == true {
                WarningLabel(Text("The collection couldn't be deleted. Try again.", bundle: .module))
            }
            AddButton(Text("New Collection…", bundle: .module)) { edited = .new }
                .disabled(summary?.contents == nil)
                .task(id: settings.isEnabled) { await summary?.follow() }
                .task(id: isAsking) {
                    guard isAsking, let deleted else { return }
                    await summary?.followLost(without: deleted.id) {
                        if !Task.isCancelled { lost = LostItems($0) }
                    }
                }
                .sheet(item: $edited) { subject in
                    if let summary { CollectionForm(subject: subject, summary: summary) }
                }
                .background {
                    CollectionQuestion(
                        isPresented: $isAsking, name: deleted?.name ?? "",
                        consequence: settings.keepsFor.consequence(limit: settings.sizeLimit), lost: lost
                    ) {
                        guard let id = deleted?.id else { return }
                        Task { await summary?.delete(id) }
                    }
                }
        } footer: {
            Text(
                "Items in a collection are kept until you delete them, and still appear in History.", bundle: .module
            )
            .foregroundStyle(.secondary)
        }
        .disabled(!settings.isEnabled)
    }

    private var none: some View {
        LabeledContent {
        } label: {
            Text("No collections", bundle: .module)
            Text("Make one to keep items that belong together.", bundle: .module)
        }
    }

    private func row(_ entry: HistoryContents.Collection) -> some View {
        let collection = entry.collection
        return LabeledContent {
            HStack {
                Button {
                    edited = .renamed(collection)
                } label: {
                    Text("Rename…", bundle: .module)
                }
                .accessibilityLabel(Text("Rename \(collection.name)", bundle: .module))
                Button {
                    (deleted, lost, isAsking) = (collection, .counting, true)
                } label: {
                    Text("Delete…", bundle: .module)
                }
                .accessibilityLabel(Text("Delete \(collection.name)", bundle: .module))
            }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: collection.name).lineLimit(2)
                    Group {
                        if entry.count == 0 {
                            Text("No items", bundle: .module)
                        } else {
                            Text("\(entry.count) items", bundle: .module)
                        }
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "circle.fill").foregroundStyle(Color(nsColor: collection.color.native))
                    .accessibilityHidden(true)
            }
        }
    }
}

extension KeepTime {
    /// What happens to the items of a collection that is deleted. They keep their date, so some may be too old already,
    /// and they take room, so older ones may have to go that weren't in it.
    func consequence(limit: SizeLimit) -> String {
        let size = Int64(limit.bytes).formatted(.byteCount(style: .file))
        return switch self {
        case .day:
            String(
                localized: """
                    Its items stay in History, but are no longer kept for good. Items older than 1 day are deleted, \
                    and the oldest ones when the history takes more than \(size). Pinned items stay.
                    """, bundle: .module)
        case .week:
            String(
                localized: """
                    Its items stay in History, but are no longer kept for good. Items older than 1 week are deleted, \
                    and the oldest ones when the history takes more than \(size). Pinned items stay.
                    """, bundle: .module)
        case .month:
            String(
                localized: """
                    Its items stay in History, but are no longer kept for good. Items older than 1 month are deleted, \
                    and the oldest ones when the history takes more than \(size). Pinned items stay.
                    """, bundle: .module)
        case .quarter:
            String(
                localized: """
                    Its items stay in History, but are no longer kept for good. Items older than 3 months are deleted, \
                    and the oldest ones when the history takes more than \(size). Pinned items stay.
                    """, bundle: .module)
        case .forever:
            String(
                localized: """
                    Its items stay in History, but are no longer kept for good. The oldest ones are deleted when the \
                    history takes more than \(size). Pinned items stay.
                    """, bundle: .module)
        }
    }
}
