import GaugeCore
import SwiftUI

/// The settings rows of a module's process list: how many processes it has, and whether they
/// are grouped by app.
public struct ProcessOptionsRows: View {
    @Bindable private var preferences: ProcessListPreferences
    private let title: LocalizedStringResource
    private let showsCount: Bool

    /// Creates the rows. `title` names the list, for example "Top processes". Without
    /// `showsCount` there is only the grouping switch, for a list whose length can't be chosen.
    public init(_ preferences: ProcessListPreferences, title: LocalizedStringResource, showsCount: Bool = true) {
        self.preferences = preferences
        self.title = title
        self.showsCount = showsCount
    }

    /// The rows.
    public var body: some View {
        if showsCount {
            SettingsPicker(selection: $preferences.topProcessCount) {
                ForEach(ProcessListPreferences.countChoices, id: \.self) { count in
                    (count == 0 ? Text("None", bundle: .module) : Text(count, format: .number)).tag(count)
                }
            } label: {
                Text(title)
            }
        }
        Toggle(isOn: $preferences.groupsProcesses) {
            Text("Group by app", bundle: .module)
        }
        .help(Text("Lists each app once, with its helpers added in.", bundle: .module))
        .disabled(showsCount && preferences.topProcessCount == 0)
    }
}
