import Foundation
import GaugeCore

/// One of the cards of the Welcome window: a module, or Combined, in the sidebar's order.
struct WelcomeItem: Identifiable {
    /// What turning a card on shows when nothing of its module is in the menu bar yet.
    enum Shows {
        /// The menu bar item with this id.
        case item(String)
        /// An item for every connected device.
        case devices
        /// The Combined item.
        case combined
    }

    /// The module's id, or ``combinedID``.
    let id: FeatureID
    /// What the module shows, in a few words.
    let subtitle: LocalizedStringResource
    let shows: Shows
    /// Whether it is on when the Welcome window first opens.
    var isOnByDefault = false
    /// What to say instead on a Mac without the item with an id.
    var subtitleWithout: (itemID: String, subtitle: LocalizedStringResource)?

    /// Battery, which is left out, not greyed out, on a Mac without a battery.
    static let batteryID: FeatureID = "battery"
    /// The Combined item, which is no module.
    static let combinedID = FeatureID(rawValue: MenuBarInstanceID.combinedID)

    static let all: [WelcomeItem] = [
        WelcomeItem(id: "cpu", subtitle: "Load, cores and top apps", shows: .item("cpu"), isOnByDefault: true),
        WelcomeItem(id: "gpu", subtitle: "Graphics load", shows: .item("cpu.gpu")),
        WelcomeItem(id: "memory", subtitle: "Usage and pressure", shows: .item("memory"), isOnByDefault: true),
        WelcomeItem(id: "disk", subtitle: "Space and activity", shows: .item("disk")),
        WelcomeItem(
            id: "sensors", subtitle: "Hottest sensor and fans", shows: .item("temperature"), isOnByDefault: true,
            subtitleWithout: ("fans", "Hottest sensor")),
        WelcomeItem(id: "network", subtitle: "Upload and download", shows: .item("network")),
        WelcomeItem(id: batteryID, subtitle: "Charge and health", shows: .item("battery")),
        WelcomeItem(id: "bluetooth", subtitle: "AirPods, mouse, keyboard", shows: .devices),
        WelcomeItem(id: "clock", subtitle: "Calendar and world clocks", shows: .item("clock")),
        WelcomeItem(id: "sound", subtitle: "Outputs and app volume", shows: .item("sound.volume")),
        WelcomeItem(id: "keepAwake", subtitle: "Stop your Mac sleeping", shows: .item("keepAwake")),
        WelcomeItem(id: combinedID, subtitle: "Several in one item", shows: .combined),
    ]
}
