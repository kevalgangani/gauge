import GaugeUI
import SwiftUI

/// The "Updates" group of the About page: how far a check or an update is, and whether Gauge checks
/// by itself.
struct UpdatesSettingsSection<Top: View>: View {
    /// What the page has above the group's heading. It is part of it, because macOS draws the headings
    /// after a group that has nothing else small and grey.
    @ViewBuilder let top: Top
    @Environment(UpdatesModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            LabeledContent {
                HStack(spacing: 8) {
                    if model.state == .checking {
                        // The title says it.
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityHidden(true)
                    }
                    Button(model.hasUpdate ? "Show Update" : "Check Now", action: model.checkNow)
                        .disabled(!model.canCheckNow)
                }
            } label: {
                Text(verbatim: model.title)
                if let detail = model.detail { Text(verbatim: detail) }
            }
            Toggle("Check for updates automatically", isOn: $model.automaticallyChecks)
                .disabled(!model.isConfigured)
        } header: {
            VStack(alignment: .leading, spacing: 28) {
                top
                Text("Updates")
            }
        }
        // The last-check time may have moved on since the window last showed it.
        .onAppear { model.refresh() }
    }
}
