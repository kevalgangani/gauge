import GaugeCore
import GaugeUI
import SwiftUI

/// The date and time, a calendar and world clocks.
///
/// It samples nothing and keeps no history: a ticker moves it on each minute, or each second
/// while seconds show, only while it is in the menu bar or its dropdown is open. The time isn't
/// monitoring, so pausing that doesn't stop it.
public final class ClockMonitor: Feature {
    /// Stable identifier, `"clock"`.
    public static let id: FeatureID = "clock"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Clock", bundle: .clockFeature)
    /// Symbol shown in Settings and in the menu bar.
    public static let symbolName = "gauge.clock"
    /// Colour of its tile in Settings.
    public static let tint = Color.red
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "The time, a calendar and world clocks.", bundle: .clockFeature)

    /// Off until the user turns it on, so no one gets a second clock unasked.
    public static let isOnByDefault = false

    let model: ClockModel
    let preferences: ClockPreferences
    let place: ClockPlace
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    private let customization: DropdownCustomization
    private let ticker: ClockTicker
    private var isStarted = false
    private var openDetails = DetailOpenCount()
    /// The Combined dropdowns that show the small face.
    private var openSummaries = DetailOpenCount()
    /// The cities the menu bar items were last listed for.
    private var listedCities: [String]
    private var onItemsChange: (@MainActor () -> Void)?

    /// Creates the clock on the system's time.
    public convenience init() {
        self.init(
            preferences: ClockPreferences(), ticker: ClockTicker(), place: ClockPlace(), settings: SettingsStore())
    }

    init(preferences: ClockPreferences, ticker: ClockTicker, place: ClockPlace, settings: SettingsStore) {
        self.preferences = preferences
        self.ticker = ticker
        self.place = place
        self.model = ClockModel { [ticker] in ticker.now }
        self.listedCities = preferences.cities
        let customization = ClockDropdown.customization(settings: settings, preferences: preferences, place: place)
        self.customization = customization
        self.dropdownCustomization = customization
        preferences.onChange = { [weak self] in self?.preferencesDidChange() }
    }

    /// Every Mac has a clock.
    public var isAvailable: Bool { true }

    /// The time isn't monitoring, so pausing that doesn't keep the clock from starting.
    public var startsWhilePaused: Bool { true }

    /// The local time, on with the module, then one item per world clock, off until added.
    public var menuBarItems: [MenuBarItem] {
        [localItem] + ClockCity.known(preferences.cities, locale: place.locale).map(item(for:))
    }

    /// Reports world clocks added, removed or moved.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        onItemsChange = onChange
    }

    /// The popover detail view.
    public var detailView: AnyView {
        AnyView(ClockDetailView(model: model, preferences: preferences, place: place, customization: customization))
    }

    /// The looks, beside the dropdown's preview, and on the Options tab the cities and the week.
    public func settingsSections(in tab: SettingsTab) -> AnyView? {
        switch tab {
        case .dropdown: AnyView(ClockStyleSettings(preferences: preferences, place: place))
        case .options: AnyView(ClockWorldClocksSettings(model: model, preferences: preferences, place: place))
        case .menuBar, .alerts: nil
        }
    }

    /// The format and seconds, under the local time's options.
    public func settingsRows(in group: SettingsRowGroup) -> AnyView? {
        guard group == .itemOptions(itemID: Self.localItemID) else { return nil }
        return AnyView(ClockOptionsView(model: model, preferences: preferences, place: place))
    }

    /// None: every option has its place above.
    public var settingsView: AnyView? { nil }

    /// Ticks until stopped; the shared timer isn't used.
    public func start(sampler: Sampler) {
        isStarted = true
        updateTicking()
    }

    /// Stops ticking.
    public func stop() {
        isStarted = false
        updateTicking()
    }

    /// Ticks while the dropdown shows the time, which it shows on the current month.
    public func detailDidOpen() {
        model.month.showToday()
        openDetails.open()
        updateTicking()
    }

    /// Stops ticking once nothing shows the time.
    public func detailDidClose() {
        guard openDetails.close() else { return }
        updateTicking()
    }

    /// Ticks for the small face in Combined, which has no second hand.
    public func summaryDidOpen() {
        openSummaries.open()
        updateTicking()
    }

    /// Stops ticking once nothing shows the time.
    public func summaryDidClose() {
        guard openSummaries.close() else { return }
        updateTicking()
    }

    /// Whether the open dropdown draws a second hand. What Combined opens under its small face doesn't.
    private var showsSecondHand: Bool {
        openDetails.isOpen && !openSummaries.isOpen && preferences.overviewStyle == .face
            && customization.visibleSectionIDs.contains(DropdownSection.overview.id)
    }

    private func updateTicking() {
        // Seconds are wanted by the menu bar when the user asked for them, and by a second hand.
        ticker.showsSeconds = (isStarted && preferences.showsSeconds) || showsSecondHand
        let isNeeded = isStarted || openDetails.isOpen || openSummaries.isOpen
        if isNeeded, model.tickedAt == nil {
            // The model holds the ticker, so the ticker mustn't hold the model.
            ticker.start { [weak model] date in model?.tickedAt = date }
        } else if !isNeeded {
            ticker.stop()
            model.tickedAt = nil
        }
    }

    private func preferencesDidChange() {
        updateTicking()
        guard preferences.cities != listedCities else { return }
        listedCities = preferences.cities
        onItemsChange?()
    }
}
