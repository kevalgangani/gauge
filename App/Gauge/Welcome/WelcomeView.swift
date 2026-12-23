import GaugeUI
import SwiftUI

/// The content of the Welcome window: the app icon, a greeting, the menu bar as it will be, a
/// two-column grid with one card per module and its switch, Launch at Login, and Continue. macOS
/// draws the window; this view sets no window background. The cards use the system's own fill colour.
struct WelcomeView: View {
    private static let width: CGFloat = 640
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
    private static let cardPadding = EdgeInsets(top: 8, leading: 11, bottom: 8, trailing: 11)
    /// Space between a card's icon and its text.
    private static let iconSpacing: CGFloat = 10
    /// How much the icon of a module this Mac has nothing for is faded.
    private static let unavailableOpacity = 0.5

    private static let columns = [
        GridItem(.flexible(), spacing: cardSpacing), GridItem(.flexible(), spacing: cardSpacing),
    ]

    @Bindable var model: WelcomeModel
    /// Runs for Continue.
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: Self.groupSpacing) {
            header
            WelcomeStrip(previews: model.previews, cornerRadius: Self.cardCornerRadius)
            LazyVGrid(columns: Self.columns, spacing: Self.cardSpacing) {
                ForEach(model.rows) { row in
                    card(row)
                }
            }
            footer
        }
        .padding(.horizontal, Self.sidePadding)
        .padding(.bottom, Self.bottomPadding)
        .frame(width: Self.width)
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
        .toggleStyle(.switch)
        .controlSize(.small)
        .disabled(!row.isAvailable)
        .padding(Self.cardPadding)
        // As high as its neighbour, whose text can need another line.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: Self.cardCornerRadius, style: .continuous))
    }

    private var footer: some View {
        VStack(spacing: Self.cardSpacing) {
            if let error = model.launchAtLoginError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
                    .toggleStyle(LeadingSwitchStyle())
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

/// macOS's own switch, before its label.
private struct LeadingSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            // The switch has the label for VoiceOver.
            configuration.label.accessibilityHidden(true)
        }
    }
}

/// The menu bar as the choices make it, with what each item shows now.
private struct WelcomeStrip: View {
    let previews: [WelcomePreview]
    let cornerRadius: CGFloat

    private static let height: CGFloat = 38

    var body: some View {
        // Too many items run out at the leading end, as behind the notch.
        ViewThatFits(in: .horizontal) {
            items.frame(maxWidth: .infinity)
            // Without a least width a frame is as wide as what is in it.
            items.frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing).clipped()
        }
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background { DesktopBackdrop() }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        // The cards say the same.
        .accessibilityHidden(true)
    }

    private var items: some View {
        HStack(spacing: 18) {
            ForEach(previews) { preview in
                switch preview.content {
                case .item(let item, let options):
                    LiveMenuBarLabel(item: item, options: options, followsStyleOverride: true)
                case .combined(let entries) where !entries.isEmpty:
                    CombinedMenuBarLabel(entries: entries, followsStyleOverride: true)
                case .combined:
                    // It has readings once it is on.
                    GaugeSymbol(SettingsPageAppearance.combined.symbolName).frame(width: 16, height: 16)
                }
            }
        }
        .fixedSize()
        .font(.system(size: MenuBarPreview.fontSize))
    }
}
