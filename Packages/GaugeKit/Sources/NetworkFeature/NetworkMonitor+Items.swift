import Foundation
import GaugeUI
import SwiftUI

extension NetworkMonitor {
    /// The "Network" item showing ↓/↑ rates in every menu bar style, and two items off by
    /// default: VPN, and Country, present only while the public address lookup knows the country.
    public var menuBarItems: [MenuBarItem] {
        [ratesItem, vpnItem, countryItem]
    }

    /// Reports the Country item appearing, going away or waiting for something else.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        refresher.onCountryPresenceChange = onChange
    }

    /// The Country item's id.
    static let countryItemID = "network.country"
    /// The VPN item's id.
    static let vpnItemID = "network.vpn"

    private var ratesItem: MenuBarItem {
        MenuBarItem(
            id: "network", title: Self.displayName, caption: Self.displayName,
            summary: LocalizedStringResource(
                "Download and upload rates across Wi-Fi and Ethernet.", bundle: .networkFeature),
            symbolName: Self.symbolName, tint: Self.tint, defaultEnabled: true,
            styleNames: [.value: LocalizedStringResource("Speed", bundle: .networkFeature)],
            sameDrawing: [.labelValue: .value],
            warningRule: nil,
            formatThreshold: { RateFormat.rate($0) },
            reading: { [model, preferences] in Self.menuBarReading(model, options: preferences.rateFormat) })
    }

    private var vpnItem: MenuBarItem {
        MenuBarItem(
            id: Self.vpnItemID, title: LocalizedStringResource("VPN", bundle: .networkFeature),
            caption: LocalizedStringResource("VPN", bundle: .networkFeature),
            summary: LocalizedStringResource(
                "A closed lock while a VPN is connected, an open one, dimmed, while not.", bundle: .networkFeature),
            symbolName: "gauge.vpn", tint: .blue, defaultEnabled: false, supportedStyles: [.value],
            styleNames: [.value: LocalizedStringResource("Symbol", bundle: .networkFeature)],
            reading: { [localNetwork] in
                Self.vpnReading(isKnown: localNetwork.configuration != nil, interface: localNetwork.vpnInterface)
            })
    }

    /// The VPN reading: the lock symbol alone, closed while connected and open and dimmed
    /// while not; VoiceOver reads "VPN connected" or "VPN not connected". Dimmed with no
    /// value until the routing state is first read.
    static func vpnReading(isKnown: Bool, interface: String?) -> MenuBarReading {
        let isOn = interface != nil
        let spoken =
            isOn
            ? String(localized: "VPN connected", bundle: .module)
            : String(localized: "VPN not connected", bundle: .module)
        return MenuBarReading(
            valueText: isKnown ? spoken : nil, fraction: nil, warningValue: nil,
            symbolName: isOn ? "gauge.vpn" : "gauge.vpn.off", valueLayout: .symbolOnly, isDimmed: !isOn)
    }

    private var countryItem: MenuBarItem {
        MenuBarItem(
            id: Self.countryItemID, title: LocalizedStringResource("Country", bundle: .networkFeature),
            caption: LocalizedStringResource("Country", bundle: .networkFeature),
            summary: LocalizedStringResource(
                "The flag of the country your public IP address is in. Needs \"Show public IP address\".",
                bundle: .networkFeature),
            symbolName: "gauge.country", tint: .blue, defaultEnabled: false, supportedStyles: [.value],
            styleNames: [.value: LocalizedStringResource("Flag", bundle: .networkFeature)],
            isPresent: preferences.showPublicAddress && refresher.countryCode != nil,
            absentText: preferences.showPublicAddress
                ? LocalizedStringResource("Not known yet", bundle: .networkFeature)
                : LocalizedStringResource("Option is off", bundle: .networkFeature),
            absentHelp: preferences.showPublicAddress
                ? nil : LocalizedStringResource("Turn on Show public IP address", bundle: .networkFeature),
            reading: { [refresher] in Self.countryReading(refresher.countryCode) })
    }

    /// The Country reading: the flag emoji alone, which VoiceOver reads as the country's
    /// name in the user's language, for example "New Zealand".
    static func countryReading(_ countryCode: String?, locale: Locale = .autoupdatingCurrent) -> MenuBarReading {
        let flag = countryCode.flatMap(PublicAddressSection.flag)
        return MenuBarReading(
            valueText: flag, fraction: nil, warningValue: nil, valueLayout: .textOnly,
            spokenValue: flag == nil ? nil : countryCode.flatMap { locale.localizedString(forRegionCode: $0) })
    }

    /// The menu bar reading for `model`: ↓ download over ↑ upload, each as a fraction of
    /// the graph's peak. The single value, meter and graph use the larger direction
    /// (native-ui spec: a single value shows the larger rate). Never a warning.
    static func menuBarReading(_ model: NetworkModel, options: RateFormatOptions = .standard) -> MenuBarReading {
        let usage = model.displayedUsage
        let rates = zip(model.downloadHistory.elements, model.uploadHistory.elements).map { max($0, $1) }
        let history = MenuBarReading.recent(rates)
        let peak = history.reduce(NetworkModel.chartFloor, max)
        let reserved = RateFormat.steadyWidthTexts(options: options)
        let pair = MenuBarPair(
            top: half(symbol: "arrow.down", label: "Download", rate: usage?.download, peak: peak, options: options),
            bottom: half(symbol: "arrow.up", label: "Upload", rate: usage?.upload, peak: peak, options: options),
            reservedValueTexts: reserved)
        return MenuBarReading(
            valueText: usage.map { RateFormat.rate(max($0.download, $0.upload), options: options) },
            fraction: usage.map { max($0.download, $0.upload) / peak },
            history: history, historyRange: 0...peak, warningValue: nil, pair: pair,
            reservedValueTexts: reserved)
    }

    private static func half(
        symbol: String, label: String.LocalizationValue, rate: Double?, peak: Double, options: RateFormatOptions
    ) -> MenuBarPair.Half {
        MenuBarPair.Half(
            symbol: symbol, label: LocalizedStringResource(label, bundle: .networkFeature),
            valueText: rate.map { RateFormat.rate($0, options: options) }, fraction: rate.map { $0 / peak })
    }
}
