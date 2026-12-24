import GaugeCore
import SwiftUI

/// A single item a feature can show in the menu bar.
///
/// The item describes *what* to show; ``MenuBarLabel`` decides *how*, so every feature
/// renders every style the same way.
@MainActor
public struct MenuBarItem: Identifiable {
    /// Unique identifier of the item, also its settings key.
    public let id: String
    /// User-visible title, shown in Settings and read by VoiceOver.
    public let title: LocalizedStringResource
    /// The short label above the value in the Label & Value style, for example "CPU".
    public let caption: LocalizedStringResource
    /// One sentence saying what the item shows, under "Show in Menu Bar" in Settings,
    /// for example "Total processor load across all cores." Empty hides the line.
    public let summary: LocalizedStringResource
    /// SF Symbol shown in the Symbol & Value and Histogram styles.
    public let symbolName: String
    /// Colour of the item's tile in Settings. Never used in the menu bar.
    public let tint: Color
    /// Whether the item is shown before the user customises anything.
    public let defaultEnabled: Bool
    /// Display styles the item can render; never empty, and the first is the default.
    public let supportedStyles: [MenuBarStyle]
    /// The id of the item whose style grid in Settings lists this item's styles too, so the two
    /// read as one item there; `nil` for an item with a grid of its own. See ``StyleChoices``.
    public let presentedUnder: String?
    /// Names that replace a style's ``MenuBarStyle/displayName`` for this item, such as "Speed"
    /// for the two lines a pair draws in Symbol & Value.
    public let styleNames: [MenuBarStyle: LocalizedStringResource]
    /// Styles this item draws exactly like another one, by the style they look like. Settings
    /// offers only the other one; a saved one keeps working.
    public let sameDrawing: [MenuBarStyle: MenuBarStyle]
    /// When the item turns red, or `nil` if it has no meaningful limit.
    public let warningRule: WarningRule?
    /// The Settings switch title for a switch-only rule (one without
    /// ``WarningRule/hasAdjustableThreshold``), for example "Highlight in red when
    /// pressure is critical". `nil` for ``LimitRow``'s "Turn red".
    public let warningSwitchTitle: LocalizedStringResource?
    /// What an alert says is wrong for a switch-only rule, which has no limit to name, for
    /// example "Memory pressure has been high for 30 seconds."
    /// (``AlertCountdown/holdTime``). Every item with such a rule needs one.
    public let alertReason: LocalizedStringResource?
    /// Formats a `warningRule` threshold for the Settings slider in the item's own unit,
    /// for example `Formatters.percent` for a load fraction. Defaults to a plain number.
    public let formatThreshold: @Sendable (Double) -> String
    /// The item id whose warning settings this item uses, so several items can share one
    /// switch and threshold. Defaults to the item's own ``id``. With an id of no item, the module
    /// shows the limit itself, in ``Feature/settingsSections(in:)`` for the Alerts tab.
    public let warningSettingsID: String
    /// Whether the thing the item shows is here now, such as a Bluetooth device being
    /// connected. An item that is not present stays off the menu bar but keeps its
    /// settings and its place in the order.
    public let isPresent: Bool
    /// What is said of the item while it is not present, such as "Not connected".
    public let absentText: LocalizedStringResource
    /// ``absentText`` while the item is not present; nil while it is.
    public var awayText: LocalizedStringResource? { isPresent ? nil : absentText }
    /// What the user can do about ``absentText``, shown as a help tag beside it; nil where there is
    /// nothing to say.
    public let absentHelp: LocalizedStringResource?
    /// ``absentHelp`` while the item is not present; nil while it is.
    public var awayHelp: LocalizedStringResource? { isPresent ? nil : absentHelp }
    /// Whether the item's alert applies: false for an item listed only so it can be chosen,
    /// such as a Bluetooth device nothing shows.
    public let isWatched: Bool
    /// Whether Add Item lists it: false for one only remembered, such as a disk image opened once.
    public let isOfferedToAdd: Bool
    /// Whether the label is dimmed while monitoring is paused: false for one that shows
    /// nothing monitored, such as the time.
    public let dimsWhenPaused: Bool
    /// Whether the item gets its own page in Settings. Items without one are set up on
    /// their feature's ``Feature/settingsPage``.
    public let hasSettingsPage: Bool
    /// Returns a style that replaces every instance's own style while the item is drawn in
    /// the menu bar, such as the battery's look for the current power state, or `nil` to
    /// keep the instance's. Called while rendering, like ``reading``, so a change re-renders
    /// the label without rebuilding the status item. An unsupported style is ignored.
    public let styleOverride: (@MainActor () -> MenuBarStyle?)?
    /// Returns the current reading. Called while rendering, so values read from an
    /// `@Observable` model keep the label live.
    public let reading: @MainActor () -> MenuBarReading

    /// Creates a menu bar item. An empty `supportedStyles` falls back to `[.value]`; left out, it
    /// is ``MenuBarStyle/standard``.
    public init(
        id: String,
        title: LocalizedStringResource,
        caption: LocalizedStringResource,
        summary: LocalizedStringResource = .blank,
        symbolName: String,
        tint: Color,
        defaultEnabled: Bool,
        supportedStyles: [MenuBarStyle] = MenuBarStyle.standard,
        presentedUnder: String? = nil,
        styleNames: [MenuBarStyle: LocalizedStringResource] = [:],
        sameDrawing: [MenuBarStyle: MenuBarStyle] = [:],
        warningRule: WarningRule? = nil,
        warningSwitchTitle: LocalizedStringResource? = nil,
        alertReason: LocalizedStringResource? = nil,
        formatThreshold: @escaping @Sendable (Double) -> String = { $0.formatted() },
        warningSettingsID: String? = nil,
        isPresent: Bool = true,
        absentText: LocalizedStringResource? = nil,
        absentHelp: LocalizedStringResource? = nil,
        hasSettingsPage: Bool = true,
        isWatched: Bool = true,
        isOfferedToAdd: Bool = true,
        dimsWhenPaused: Bool = true,
        styleOverride: (@MainActor () -> MenuBarStyle?)? = nil,
        reading: @escaping @MainActor () -> MenuBarReading
    ) {
        self.id = id
        self.title = title
        self.caption = caption
        self.summary = summary
        self.symbolName = symbolName
        self.tint = tint
        self.defaultEnabled = defaultEnabled
        self.supportedStyles = supportedStyles.isEmpty ? [.value] : supportedStyles
        self.presentedUnder = presentedUnder
        self.styleNames = styleNames
        self.sameDrawing = sameDrawing
        self.warningRule = warningRule
        self.warningSwitchTitle = warningSwitchTitle
        self.alertReason = alertReason
        self.formatThreshold = formatThreshold
        self.warningSettingsID = warningSettingsID ?? id
        self.isPresent = isPresent
        self.absentText = absentText ?? LocalizedStringResource("Not connected", bundle: .gaugeUI)
        self.absentHelp = absentHelp
        self.hasSettingsPage = hasSettingsPage
        self.isWatched = isWatched
        self.isOfferedToAdd = isOfferedToAdd
        self.dimsWhenPaused = dimsWhenPaused
        self.styleOverride = styleOverride
        self.reading = reading
    }

    /// Returns `stored` if this item supports it, otherwise the item's default style.
    public func resolvedStyle(_ stored: MenuBarStyle?) -> MenuBarStyle {
        guard let stored, supportedStyles.contains(stored) else { return defaultStyle }
        return stored
    }

    /// The first supported style (`init` guarantees there is one).
    var defaultStyle: MenuBarStyle { supportedStyles.first ?? .value }
}
