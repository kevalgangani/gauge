import GaugeUI
import SwiftUI

/// The Memory item's own row among its options.
struct MemoryItemRows: View {
    @Bindable var preferences: MemoryPreferences

    var body: some View {
        Toggle(isOn: $preferences.countsInactiveAsFree) {
            Text("Count inactive memory as free", bundle: .module)
        }
        .help(Text("Used memory leaves out app memory macOS hasn't used recently.", bundle: .module))
    }
}
