import AppKit
import GaugeCore
import SwiftUI

/// An app the user has named in Settings, whether or not it is still installed.
public struct ChosenApp: Identifiable {
    /// Its bundle identifier.
    public let id: String
    /// Its name, as Finder shows it.
    public let name: String
    /// Its icon, or that of any app when it is gone.
    public let icon: NSImage

    /// The apps with `ids`, by name. One that is gone has the name `names` knows it by, or else its identifier.
    @MainActor
    public static func sorted(
        _ ids: some Sequence<String>, names: [String: String] = [:],
        from applications: any ApplicationResolving = WorkspaceApplications()
    ) -> [ChosenApp] {
        ids.map { id in
            let app = applications.application(bundleID: id)
            return ChosenApp(
                id: id, name: app?.name ?? names[id] ?? id,
                icon: app?.icon ?? NSWorkspace.shared.icon(for: .applicationBundle))
        }
        .sortedByName(\.name, id: \.id)
    }

    /// The bundle identifiers of the apps at `urls`, each once.
    @MainActor
    public static func ids(
        at urls: [URL], from applications: any ApplicationResolving = WorkspaceApplications()
    ) -> [String] {
        urls.compactMap(applications.bundleID(ofAppAt:)).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

/// A chosen app in Settings, with what is chosen for it and a button to take it off the list.
public struct ChosenAppRow<Choice: View>: View {
    private let app: ChosenApp
    private let remove: () -> Void
    private let choice: Choice

    /// Creates the row. `remove` runs when its button is pressed, and `choice` stands before that.
    public init(app: ChosenApp, remove: @escaping () -> Void, @ViewBuilder choice: () -> Choice = { EmptyView() }) {
        self.app = app
        self.remove = remove
        self.choice = choice()
    }

    /// The row.
    public var body: some View {
        LabeledContent {
            HStack {
                choice
                RemoveButton(Text(verbatim: app.name), action: remove)
            }
        } label: {
            Label {
                Text(verbatim: app.name)
            } icon: {
                Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
            }
        }
    }
}
