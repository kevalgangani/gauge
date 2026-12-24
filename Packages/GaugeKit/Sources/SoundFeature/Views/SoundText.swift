import AppKit
import GaugeCore
import SwiftUI
import SystemKit

/// Words the views share.
enum SoundText {
    /// What stands in a volume's place while the device or the app is muted.
    static var muted: String { String(localized: "Muted", bundle: .module) }

    /// A device's volume as text, 1 being 100%.
    static func volume(_ volume: Double, isMuted: Bool) -> String { isMuted ? muted : Formatters.percent(volume) }

    /// How a device connects; nil when there's nothing useful to say.
    static func connection(_ transport: AudioTransport) -> LocalizedStringResource? {
        switch transport {
        case .builtIn: LocalizedStringResource("Built-in", bundle: .soundFeature)
        case .usb: .verbatim("USB")
        case .bluetooth: .verbatim("Bluetooth")  // not a text: a name, the same in every language.
        case .airPlay: .verbatim("AirPlay")
        case .hdmi: .verbatim("HDMI")
        case .displayPort: .verbatim("DisplayPort")
        case .thunderbolt: .verbatim("Thunderbolt")  // not a text: a name, the same in every language.
        case .virtual: LocalizedStringResource("Virtual", bundle: .soundFeature)
        case .aggregate: LocalizedStringResource("Aggregate", bundle: .soundFeature)
        case .other: nil
        }
    }
}
