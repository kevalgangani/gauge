import Foundation
import GaugeCore

/// One of the menu bar items the Welcome window offers, in menu bar order.
///
/// The row shows the item's own title and symbol when this Mac has it. The title and symbol
/// here are for the greyed-out row of an item this Mac can't read.
struct WelcomeItem {
    /// The menu bar item's id.
    let id: String
    /// The module the item belongs to, which gives the greyed-out row its colour.
    let featureID: FeatureID
    let title: LocalizedStringResource
    /// What the item shows, in a few words.
    let subtitle: LocalizedStringResource
    let symbolName: String
    /// Whether the item is on when the Welcome window first opens.
    let isOnByDefault: Bool

    /// The battery item, which is left out, not greyed out, on a Mac without a battery.
    static let batteryID = "battery"

    static let all: [WelcomeItem] = [
        WelcomeItem(
            id: "cpu", featureID: "cpu", title: "CPU", subtitle: "Load across all cores", symbolName: "gauge.cpu",
            isOnByDefault: true),
        WelcomeItem(
            id: "memory", featureID: "memory", title: "Memory", subtitle: "Usage and pressure",
            symbolName: "gauge.memory", isOnByDefault: true),
        WelcomeItem(
            id: "temperature", featureID: "sensors", title: "Temperature", subtitle: "Hottest sensor",
            symbolName: "gauge.temperature", isOnByDefault: true),
        WelcomeItem(
            id: "fans", featureID: "sensors", title: "Fans", subtitle: "Fan speed", symbolName: "gauge.fans",
            isOnByDefault: false),
        WelcomeItem(
            id: "network", featureID: "network", title: "Network", subtitle: "Upload and download",
            symbolName: "gauge.network", isOnByDefault: false),
        WelcomeItem(
            id: "disk", featureID: "disk", title: "Disk", subtitle: "Space and activity", symbolName: "gauge.disk",
            isOnByDefault: false),
        WelcomeItem(
            id: batteryID, featureID: "battery", title: "Battery", subtitle: "Charge and health",
            symbolName: "gauge.battery.full", isOnByDefault: false),
    ]
}
