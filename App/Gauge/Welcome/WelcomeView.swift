import GaugeUI
import SwiftUI

/// The content of the Welcome window: the app icon, a greeting, the menu bar as it will be, a
/// two-column grid with one card per module and its switch, Launch at Login, and Continue. macOS
/// draws the window; this view sets no window background. The cards use the system's own fill colour.
struct WelcomeView: View {
    private static let iconSide: CGFloat = 72
    /// Space between the icon, the title and the line under it.
    private static let headerSpacing: CGFloat = 8
    /// Margin on each side of the grid and the notes under it.
    private static let sidePadding: CGFloat = 36
    private static let bottomPadding: CGFloat = 28
    /// Space above and below the strip and the grid.
    private static let groupSpacing: CGFloat = 20
    /// Space between cards, and between the notes under the grid.
    private static let cardSpacing: CGFloat = 8
    private static let cardCornerRadius: CGFloat = 9
    private static let stripHeight: CGFloat = 38
    private static let cardPadding = EdgeInsets(top: 8, leading: 11, bottom: 8, trailing: 11)
    /// Space between a card's icon and its text.
    private static let iconSpacing: CGFloat = 10
    /// How much the icon of a module this Mac has nothing for is faded.
    private static let unavailableOpacity = 0.5

    private static let columns = [
        GridItem(.flexible(), spacing: cardSpacing), GridItem(.flexible(), spacing: cardSpacing),
    ]

    @Bindable var model: WelcomeModel
    /// Less of it shows how longer texts of another language fit.
    var width: CGFloat = 640
    /// Runs for Continue.
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: Self.groupSpacing) {
            header
            MenuBarStrip(
                model: model.settingsModel, instances: model.instances, combinedEntries: model.combinedEntries
            )
            .padding(.horizontal, 5)
            .frame(height: Self.stripHeight)
            // It is drawn past its edges.
            .clipShape(RoundedRectangle(cornerRadius: Self.cardCornerRadius, style: .continuous))
            LazyVGrid(columns: Self.columns, spacing: Self.cardSpacing) {
                ForEach(model.rows) { row in
                    card(row)
                }
            }
            footer
        }
        .padding(.horizontal, Self.sidePadding)
        .padding(.bottom, Self.bottomPadding)
        .frame(width: width)
    }

    private var header: some View {
        VStack(spacing: Self.headerSpacing) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: Self.iconSide, height: Self.iconSide)
                .accessibilityHidden(true)
            Text("Welcome to Gauge")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Choose what to show in your menu bar. You can change it any time.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func card(_ row: WelcomeModel.Row) -> some View {
        Toggle(isOn: Binding(get: { model.isOn(row) }, set: { model.setOn($0, row) })) {
            HStack(spacing: Self.iconSpacing) {
                SidebarIcon(symbolName: row.appearance.symbolName, tint: row.appearance.tint)
                    // A disabled switch greys its text, but not a coloured icon.
                    .opacity(row.isAvailable ? 1 : Self.unavailableOpacity)
                VStack(alignment: .leading, spacing: 1) {
                    row.appearance.title
                    Text(row.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .toggleStyle(LabelledSwitchStyle(isSwitchFirst: false))
        .disabled(!row.isAvailable)
        .padding(Self.cardPadding)
        // As high as its neighbour, whose text can need another line.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: Self.cardCornerRadius, style: .continuous))
    }

    private var footer: some View {
        VStack(spacing: Self.cardSpacing) {
            if let error = model.launchAtLoginError {
                LaunchAtLoginError(error: error)
            }
            if model.showsNothing {
                Text("Gauge will have nothing in the menu bar. You can turn items on in Settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Toggle("Launch at login", isOn: $model.launchAtLogin)
                    .toggleStyle(LabelledSwitchStyle(isSwitchFirst: true))
                    .help("Start Gauge when you log in")
                Spacer(minLength: 16)
                Button(action: onContinue) {
                    Text("Continue").frame(minWidth: 96)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// macOS's own small switch before or after its label. The switch has the label for VoiceOver too:
/// outside of a form macOS leaves it without a name.
private struct LabelledSwitchStyle: ToggleStyle {
    let isSwitchFirst: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            if !isSwitchFirst { label(configuration) }
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            if isSwitchFirst { label(configuration) }
        }
    }

    private func label(_ configuration: Configuration) -> some View {
        configuration.label.accessibilityHidden(true)
    }
}
