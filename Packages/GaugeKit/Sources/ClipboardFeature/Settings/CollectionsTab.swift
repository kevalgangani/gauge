import GaugeUI
import SwiftUI

/// The rows of Clipboard's Collections tab, as sections for the app's form.
struct CollectionsTab: View {
    let settings: ClipboardSettings
    let summary: HistorySummary?
    @State private var edited: CollectionForm.Subject?
    /// The collection that is to be deleted, kept until its question is gone.
    @State private var deleted: ClipCollection?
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
                .sheet(item: $edited) { subject in
                    if let summary { CollectionForm(subject: subject, summary: summary) }
                }
                .confirmationDialog(question, isPresented: $isAsking, presenting: deleted) { collection in
                    Button(role: .destructive) {
                        Task { await summary?.delete(collection.id) }
                    } label: {
                        Text("Delete Collection", bundle: .module)
                    }
                    Button(role: .cancel) {
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                } message: { _ in
                    Text(
                        """
                        Its items stay in History. From then on they are deleted like any others, once they are old \
                        or need too much room.
                        """, bundle: .module)
                }
        } footer: {
            Text(
                "Items in a collection are kept until you delete them, and still appear in History.", bundle: .module
            )
            .foregroundStyle(.secondary)
        }
        .disabled(!settings.isEnabled)
    }

    private var question: Text { Text("Delete “\(deleted?.name ?? "")”?", bundle: .module) }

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
                    (deleted, isAsking) = (collection, true)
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
