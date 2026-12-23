import GaugeCore
import GaugeUI
import SwiftUI

/// The Settings window, laid out like System Settings and drawn by macOS: a
/// `NavigationSplitView` whose sidebar lists General, one row per module and one for the
/// Combined item (each with its on/off switch), and About, and the selected page as a grouped `Form`.
///
/// The window, the sidebar, its selection and the toolbar are the system's own on every
/// supported macOS; this view draws none of them. The sidebar list takes keyboard focus
/// when the window opens, and gets it back when the app is reactivated if it had it
/// before. A page is always selected.
struct SettingsView: View {
    /// A sidebar destination.
    enum Pane: Hashable {
        case general
        /// A module's page, by feature id.
        case module(FeatureID)
        case combined
        case appSwitcher
        case about
    }

    /// The sidebar's fixed width, as in System Settings.
    private static let sidebarWidth: CGFloat = 214
    /// The content's size, below the toolbar, when the window opens: with the 52 pt unified
    /// toolbar the window is 780 × 566. The width is fixed, as in System Settings; the
    /// height is the smallest the window gets, and it can be dragged taller for long pages.
    private static let windowSize = CGSize(width: 780, height: 514)

    let model: SettingsModel
    let appSwitcher: any SettingsTool
    @State private var selection: Pane = .general
    @FocusState private var isSidebarFocused: Bool
    /// Whether the sidebar had keyboard focus when the app was last deactivated.
    @State private var sidebarHadFocus = true
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        NavigationSplitView {
            sidebar
                // The column width alone leaves the sidebar narrower on recent macOS, which
                // clips the module switches; the frame holds it at the intended width.
                .frame(minWidth: Self.sidebarWidth)
                .navigationSplitViewColumnWidth(
                    min: Self.sidebarWidth, ideal: Self.sidebarWidth, max: Self.sidebarWidth
                )
                // System Settings has no sidebar toggle; neither does this window.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                // A line always divides the toolbar from the page. macOS draws one only
                // once the page scrolls under the toolbar; this one sits in the same place.
                // Below it the grouped form keeps 20 pt above the first card, the same as
                // its side margins.
                .overlay(alignment: .top) { Divider() }
        }
        .overlay(alignment: .topLeading) {
            SettingsWindowTracker()
                .frame(width: 0, height: 0)
        }
        // A clicked alert whose module has nothing in the menu bar opens the module's page.
        .onChange(of: model.requestedModule, initial: true) { _, id in
            guard let id else { return }
            selection = .module(id)
            model.requestedModule = nil
        }
        .frame(width: Self.windowSize.width)
        .frame(minHeight: Self.windowSize.height, idealHeight: Self.windowSize.height, maxHeight: .infinity)
    }

    private var sidebar: some View {
        List(selection: sidebarSelection) {
            row(.general)
                .tag(Pane.general)
            Section("Modules") {
                ForEach(model.modules) { module in
                    moduleRow(module)
                        .tag(Pane.module(module.id))
                }
                switchRow(.combined, isOn: combinedBinding)
                    .tag(Pane.combined)
            }
            Section("Tools") {
                switchRow(.appSwitcher, isOn: appSwitcherBinding)
                    .tag(Pane.appSwitcher)
            }
            Section("Gauge") {
                row(.about)
                    .tag(Pane.about)
            }
        }
        .listStyle(.sidebar)
        .focused($isSidebarFocused)
        .onAppear { isSidebarFocused = true }
        // The list loses focus when the app is deactivated. Take it back on return, but
        // only if it had it: someone who tabbed to a control keeps their place.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            sidebarHadFocus = isSidebarFocused
        }
        .onChange(of: appearsActive) { _, isActive in
            if isActive && sidebarHadFocus { isSidebarFocused = true }
        }
    }

    /// The list's selection. ⌘-clicking the selected row asks to clear it; that is ignored,
    /// so the sidebar always shows which page is open.
    private var sidebarSelection: Binding<Pane?> {
        Binding(
            get: { selection },
            set: { newValue in
                if let newValue { selection = newValue }
            })
    }

    /// A module's row: its icon and name, and a small switch that turns the module on or off.
    private func moduleRow(_ module: SettingsModel.Module) -> some View {
        switchRow(.module(module.feature), isOn: moduleBinding(module.id))
    }

    /// A row with a small switch after the page's name, for a module or Combined.
    private func switchRow(_ appearance: SettingsPageAppearance, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 4) {
            // Takes its full width: in a sidebar row next to a switch, the label is otherwise
            // offered too little room and truncates short names such as "Memory".
            row(appearance)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Toggle(isOn: isOn) { appearance.title }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .fixedSize()
        }
    }

    private var appSwitcherBinding: Binding<Bool> {
        Binding(get: { appSwitcher.isEnabled }, set: { appSwitcher.isEnabled = $0 })
    }

    private var combinedBinding: Binding<Bool> {
        Binding(get: { model.combined.isEnabled }, set: { model.combined.setEnabled($0) })
    }

    private func moduleBinding(_ id: FeatureID) -> Binding<Bool> {
        Binding(get: { model.isModuleEnabled(id) }, set: { model.setModuleEnabled($0, id) })
    }

    private func row(_ page: SettingsPageAppearance) -> some View {
        Label {
            page.title
        } icon: {
            SidebarIcon(symbolName: page.symbolName, tint: page.tint)
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection {
        case .module(let id):
            if let module = model.modules.first(where: { $0.id == id }) {
                ModuleSettingsPane(model: model, module: module)
                    .navigationTitle(SettingsPageAppearance.module(module.feature).title)
                    // A fresh form per module, so one page's scroll position isn't reused.
                    .id(id)
            }
        case .combined:
            CombinedSettingsPane(model: model)
                .navigationTitle("Combined")
        case .appSwitcher:
            Form {
                Section {
                    SettingsPageHeader(appearance: .appSwitcher)
                }
                ForEach(appSwitcher.tabs) { $0.content }
            }
            .formStyle(.grouped)
            .navigationTitle("App Switcher")
        case .about:
            AboutPane()
                .navigationTitle("About")
        case .general:
            GeneralSettingsPane(model: model)
                .navigationTitle("General")
        }
    }
}
