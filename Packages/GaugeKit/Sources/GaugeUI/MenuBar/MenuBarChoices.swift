import GaugeCore

/// Changes to what is in the menu bar that aren't saved yet. ``MenuBarLayout`` can show the menu bar
/// they make, and saving them makes the same one.
public struct MenuBarChoices {
    /// Modules to turn on or off, by id.
    public var modules: [FeatureID: Bool] = [:]
    /// Items to show, with every instance they had, or to hide, by id.
    public var items: [String: Bool] = [:]
    /// Whether to turn the Combined item on or off; nil leaves it as it is.
    public var isCombinedOn: Bool?

    /// No change.
    public init() {}
}
