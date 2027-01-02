import GaugeUI
import SwiftUI

/// Makes a collection, or names one anew and gives it another color.
struct CollectionForm: View {
    enum Subject: Identifiable {
        case new
        case renamed(ClipCollection)

        var id: Int64? { collection?.id }
        var collection: ClipCollection? {
            switch self {
            case .new: nil
            case .renamed(let collection): collection
            }
        }
    }

    let subject: Subject
    let summary: HistorySummary
    @State private var name: String
    @State private var color: CollectionColor
    @State private var isSaving = false
    /// Why it wasn't saved the last time; nil once something else is typed.
    @State private var failure: (any Error)?
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss

    init(subject: Subject, summary: HistorySummary) {
        self.subject = subject
        self.summary = summary
        _name = State(initialValue: subject.collection?.name ?? "")
        _color = State(initialValue: subject.collection?.color ?? summary.nextColor)
    }

    /// Why it can't have the name that is typed. Another place may have taken it just now.
    private var nameError: CollectionNameError? {
        failure as? CollectionNameError ?? summary.nameError(name, for: subject.id)
    }

    /// Whether it was deleted while this is open. There is nothing to rename then.
    private var isGone: Bool {
        subject.id.map { failure as? ClipStoreError == .notFound || summary.isGone($0) } ?? false
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField(text: $name) { Text("Name", bundle: .module) }
                        .focused($isTyping)
                        .onSubmit(save)
                    SettingsPicker(selection: $color) {
                        ForEach(CollectionColor.allCases, id: \.self) { choice in
                            Label {
                                Text(choice.name)
                            } icon: {
                                if let dot = choice.dot { Image(nsImage: dot) }
                            }
                            .tag(choice)
                        }
                    } label: {
                        Text("Color", bundle: .module)
                    }
                } header: {
                    title
                } footer: {
                    hint
                }
            }
            .formStyle(.grouped)
            // As high as its rows: the sheet has nothing to scroll.
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            buttons
        }
        .disabled(isSaving)
        .frame(width: 400)
        .onAppear { isTyping = true }
        .onChange(of: name) { failure = nil }
    }

    private var title: Text {
        switch subject {
        case .new: Text("New Collection", bundle: .module)
        case .renamed: Text("Rename Collection", bundle: .module)
        }
    }

    /// It always has its line, so nothing moves while a name is typed.
    @ViewBuilder private var hint: some View {
        switch nameError {
        case _ where isGone: WarningLabel(Text("This collection was deleted.", bundle: .module))
        case .empty?: Text("A collection needs a name.", bundle: .module).foregroundStyle(.secondary)
        case .taken?: WarningLabel(Text("That name is already used.", bundle: .module))
        case nil where failure != nil: WarningLabel(Text("That couldn't be saved. Try again.", bundle: .module))
        case nil: Text(verbatim: " ").accessibilityHidden(true)
        }
    }

    private var buttons: some View {
        HStack {
            Spacer()
            Button {
                dismiss()
            } label: {
                Text("Cancel", bundle: .module)
            }
            .keyboardShortcut(.cancelAction)
            Button(action: save) {
                switch subject {
                case .new: Text("Create", bundle: .module)
                case .renamed: Text("Rename", bundle: .module)
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(nameError != nil || isGone)
        }
        .padding([.horizontal, .bottom], 20)
    }

    private func save() {
        guard nameError == nil, !isGone, !isSaving else { return }
        isSaving = true
        Task {
            do {
                try await summary.save(name, color, as: subject.id)
                dismiss()
            } catch {
                failure = error
            }
            isSaving = false
        }
    }
}
