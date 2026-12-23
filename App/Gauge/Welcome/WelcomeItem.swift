import SwiftUI

/// One of the menu bar items the Welcome window offers, in menu bar order.
///
/// The row shows the item's own title, symbol and colour when this Mac has it. The ones here
/// are for the greyed-out row of an item this Mac can't read.
struct WelcomeItem {
    /// The menu bar item's id.
    let id: String
    let title: LocalizedStringResource
    /// What the item shows, in a few words.
    let subtitle: LocalizedStringResource
    let symbolName: String
    let tint: Color
    /// Whether the item is on when the Welcome window first opens.
    let isOnByDefault: Bool

    /// The battery item, which is left out, not greyed out, on a Mac without a battery.
    static let batteryID = "battery"

    static let all: [WelcomeItem] = [
        WelcomeItem(
            id: "cpu", title: "CPU", subtitle: "Load across all cores", symbolName: "gauge.cpu", tint: .blue,
            isOnByDefault: true),
        WelcomeItem(
            id: "memory", title: "Memory", subtitle: "Usage and pressure", symbolName: "gauge.memory",
            tint: .green, isOnByDefault: true),
        WelcomeItem(
            id: "temperature", title: "Temperature", subtitle: "Hottest sensor",
            symbolName: "gauge.temperature", tint: .orange, isOnByDefault: true),
        WelcomeItem(
            id: "fans", title: "Fans", subtitle: "Fan speed", symbolName: "gauge.fans", tint: .orange,
            isOnByDefault: false),
        WelcomeItem(
            id: "network", title: "Network", subtitle: "Upload and download", symbolName: "gauge.network",
            tint: .purple, isOnByDefault: false),
        WelcomeItem(
            id: "disk", title: "Disk", subtitle: "Space and activity", symbolName: "gauge.disk",
            tint: .gray, isOnByDefault: false),
        WelcomeItem(
            id: batteryID, title: "Battery", subtitle: "Charge and health", symbolName: "gauge.battery.full",
            tint: .green, isOnByDefault: false),
    ]
}
