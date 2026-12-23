import GaugeCore
import SwiftUI

/// A self-contained monitoring feature (CPU, memory, ...) hosted by the app.
///
/// Uses `AnyView` rather than associated types so the app can hold `[any Feature]`.
@MainActor
public protocol Feature: AnyObject, HistorySource {
    /// Stable identifier used for settings and ordering.
    static var id: FeatureID { get }
    /// User-visible name of the feature.
    static var displayName: LocalizedStringResource { get }
    /// SF Symbol name representing the feature, shown beside its name in Settings.
    static var symbolName: String { get }
    /// Colour of the feature's tile in Settings. Never used in the menu bar.
    static var tint: Color { get }
    /// One sentence saying what the feature is for, under its name in Settings.
    static var summary: LocalizedStringResource { get }
    /// Whether the module is on until the user says otherwise. Defaults to `true`.
    static var isOnByDefault: Bool { get }
    /// Whether the feature can run on this machine.
    var isAvailable: Bool { get }
    /// Items this feature contributes to the menu bar.
    var menuBarItems: [MenuBarItem] { get }
    /// The popover detail view.
    var detailView: AnyView { get }
    /// Optional rows for the "Dropdown" group of the feature's Settings pages.
    ///
    /// Return bare rows: `Toggle`s, ``SettingsPicker``s (not bare `Picker`s) and
    /// `LabeledContent`s. The app places them in a "Dropdown" `Section` of the page's
    /// grouped `Form`, so each top-level view, including each view a `ForEach` expands
    /// into, becomes one row of that section. Don't wrap them in a `Form`, `Section` or
    /// stack.
    var settingsView: AnyView? { get }
    /// Commands shown below the dropdown's tiles, such as "Open Activity Monitor".
    ///
    /// The app appends its own "Gauge Settings" item, so don't include one.
    var menuItems: [DropdownMenuItem] { get }
    /// Keyboard shortcuts for the feature's own actions, listed under Hotkeys in Settings.
    var shortcuts: [FeatureShortcut] { get }
    /// The charts of this feature's history window, top to bottom; empty for no history window.
    var historyCharts: [HistoryChartSpec] { get }
    /// The dropdown the menu bar item `itemID` opens. Defaults to ``detailView``; override it
    /// when the feature's items open different dropdowns.
    func detailView(for itemID: String) -> AnyView
    /// The commands below `itemID`'s dropdown. Defaults to ``menuItems``.
    func menuItems(for itemID: String) -> [DropdownMenuItem]
    /// The history charts shown on hover over the graph of `itemID`'s dropdown. Defaults to
    /// ``historyCharts``.
    func historyCharts(for itemID: String) -> [HistoryChartSpec]
    /// The "Dropdown" rows of `itemID`'s Settings page. Defaults to ``settingsView``.
    func settingsView(for itemID: String) -> AnyView?
    /// Asks the feature to call `onChange` whenever ``menuBarItems`` changes on its own,
    /// such as when a device connects. The app reloads the menu bar and Settings then.
    func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void)
    /// Extra sections appended to `itemID`'s Settings page, after "Dropdown".
    func settingsSections(for itemID: String) -> AnyView?
    /// The feature's own rows in `tab` of its Settings page, or nil for none. Return whole
    /// `Section`s, without a `Form`: the app asks once per feature, not once per item, and adds
    /// what every feature has (items, sections, colours, limits, shortcut) itself.
    func settingsSections(in tab: SettingsTab) -> AnyView?
    /// A Settings page of the feature's own, listed under Menu Bar Items when none of its
    /// items has a page (``MenuBarItem/hasSettingsPage``).
    var settingsPage: FeatureSettingsPage? { get }
    /// The feature's dropdown layout, colours and apps row, shared by its dropdowns and
    /// Edit Dropdown; nil when the dropdown can't be edited.
    var dropdownCustomization: DropdownCustomization? { get }
    /// The feature's block in the Combined dropdown, under the module's name. Defaults to
    /// ``detailView`` drawn as a summary (`\.isDropdownSummary`): its first shown section, by
    /// the user's Edit Dropdown layout, without its header.
    var combinedSummary: AnyView { get }
    /// Other modules the feature's dropdown shows one line of, each as a section.
    var relatedModules: [RelatedModule] { get }
    /// The value other modules' dropdowns show for this feature, for example "17%"; nil for none.
    /// Read while rendering, like a menu bar item's reading.
    var relatedValue: String? { get }
    /// Begins sampling by subscribing to the shared sampler.
    func start(sampler: Sampler)
    /// Stops sampling and releases subscriptions.
    func stop()
    /// Called when monitoring is paused (`true`) or resumed (`false`) while the feature runs.
    /// Paused, the feature does nothing in the background beyond the shared sampler (which
    /// the app stops): no timers, no lookups, no watchers. Resumed, it picks them up again
    /// without forgetting what it knew. The app never starts a feature while paused, unless
    /// it ``startsWhilePaused``.
    func setPaused(_ paused: Bool)
    /// Whether the feature is started even while monitoring is paused, as one that acts rather
    /// than monitors is. Defaults to `false`: it waits for resume.
    var startsWhilePaused: Bool { get }
    /// Drops the previous sample that rates and deltas are measured from, so the first
    /// sample after a pause starts afresh instead of averaging over the pause. Values shown
    /// are kept.
    func resetBaseline()
    /// Called when the detail view becomes visible.
    func detailDidOpen()
    /// Called when the detail view is dismissed.
    func detailDidClose()
}

extension Feature {
    /// The conforming type's `id`, reachable from an `any Feature` value.
    public var featureID: FeatureID { Self.id }

    /// Grey, like a page without a colour of its own.
    public static var tint: Color { .gray }

    /// No description.
    public static var summary: LocalizedStringResource { "" }

    /// A module is on until switched off.
    public static var isOnByDefault: Bool { true }

    /// No extra menu items: the dropdown shows only the app's own "Gauge Settings".
    public var menuItems: [DropdownMenuItem] { [] }

    /// No shortcuts of its own.
    public var shortcuts: [FeatureShortcut] { [] }

    /// No history window until the feature describes its charts.
    public var historyCharts: [HistoryChartSpec] { [] }

    /// Every item opens the feature's one dropdown.
    public func detailView(for itemID: String) -> AnyView { detailView }

    /// Every item's dropdown shows the feature's commands.
    public func menuItems(for itemID: String) -> [DropdownMenuItem] { menuItems }

    /// Every item's dropdown shows all of the feature's history charts.
    public func historyCharts(for itemID: String) -> [HistoryChartSpec] { historyCharts }

    /// Every item's Settings page shows the feature's dropdown rows.
    public func settingsView(for itemID: String) -> AnyView? { settingsView }

    /// Nothing runs in the background beyond the shared sampler.
    public func setPaused(_ paused: Bool) {}

    /// A feature turned on while monitoring is paused waits for resume.
    public var startsWhilePaused: Bool { false }

    /// No baseline to drop.
    public func resetBaseline() {}

    /// The items never change on their own.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {}

    /// No sections beyond "Dropdown".
    public func settingsSections(for itemID: String) -> AnyView? { nil }

    /// No rows of the feature's own in any tab.
    public func settingsSections(in tab: SettingsTab) -> AnyView? { nil }

    /// No page of the feature's own.
    public var settingsPage: FeatureSettingsPage? { nil }

    /// The detail view's first shown section; see ``DropdownSummary``.
    public var combinedSummary: AnyView {
        AnyView(detailView.environment(\.isDropdownSummary, true))
    }

    /// The dropdown shows no other module.
    public var relatedModules: [RelatedModule] { [] }

    /// Nothing for other modules to show.
    public var relatedValue: String? { nil }

    /// The dropdown can't be edited.
    public var dropdownCustomization: DropdownCustomization? { nil }

    /// The sections Edit Dropdown lists, in their default order; empty for no Edit Dropdown.
    public var dropdownSections: [DropdownSection] { dropdownCustomization?.sections ?? [] }

    /// The colours Edit Dropdown offers.
    public var dropdownColors: [DropdownColorWell] { dropdownCustomization?.colorWells ?? [] }

    /// History is keyed by the feature's own id.
    public var historySourceID: FeatureID { Self.id }

    /// Features report nothing to history until they opt in.
    public func historyValues() -> [HistoryValue] { [] }
}
