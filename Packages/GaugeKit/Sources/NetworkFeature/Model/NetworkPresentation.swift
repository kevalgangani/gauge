import Foundation
import SystemKit

/// One hardware adapter as the Interfaces section lists it.
struct InterfaceRow: Equatable, Identifiable {
    /// Whether the adapter carries traffic.
    enum State: Equatable {
        /// Up, running and addressed: its current rates (once known) and preferred address.
        case connected(rate: InterfaceRate?, address: String?)
        /// Present but without a link or an address.
        case notConnected
        /// The Wi-Fi radio is switched off.
        case off
    }

    /// The BSD name, for example "en0".
    let id: String
    /// The name System Settings uses, for example "Wi-Fi".
    let displayName: String
    /// Wi-Fi or Ethernet.
    let kind: HardwarePort.Kind
    /// Whether it is connected.
    let state: State
    /// The Wi-Fi link line, such as "−52 dBm · 866 Mbps · Channel 36 (5 GHz)"; Wi-Fi only.
    let wifiDetail: String?

    var isConnected: Bool {
        if case .connected = state { return true }
        return false
    }
}

/// Turns snapshots into what the Network dropdown shows. Pure, so it is tested without views.
enum NetworkPresentation {
    private static let separator = " · "
    private static let minusSign = "\u{2212}"
    private static let linkLocalIPv6Prefix = "fe80:"

    /// One row per hardware Wi-Fi or Ethernet port: the primary interface first, then the
    /// other connected ones, then those that aren't connected (only with `showInactive`).
    ///
    /// A port that isn't connected is listed only when it backs a network service System
    /// Settings shows, so hidden ports and Thunderbolt Bridge members never appear.
    static func rows(
        snapshot: NetworkSnapshot?, usage: NetworkUsage?, showInactive: Bool, showWiFiName: Bool
    ) -> [InterfaceRow] {
        guard let snapshot else { return [] }
        let rows = snapshot.ports.filter { $0.kind == .wifi || $0.kind == .ethernet }.compactMap { port in
            let row = row(for: port, in: snapshot, usage: usage, showWiFiName: showWiFiName)
            return row.isConnected || port.hasNetworkService ? row : nil
        }
        let visible = showInactive ? rows : rows.filter(\.isConnected)
        return visible.enumerated().sorted { lhs, rhs in
            let left = rank(lhs.element, primary: snapshot.primaryInterface)
            let right = rank(rhs.element, primary: snapshot.primaryInterface)
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
    }

    /// The address worth showing: the first IPv4, else the first IPv6 that isn't link-local.
    static func preferredAddress(ipv4: [String], ipv6: [String]) -> String? {
        ipv4.first ?? ipv6.first { !$0.lowercased().hasPrefix(linkLocalIPv6Prefix) }
    }

    /// The Wi-Fi link line: network name (only with `showName`), signal, rate and channel,
    /// for example "HomeNet · −52 dBm · 866 Mbps · Channel 36 (5 GHz)". "Not Connected"
    /// when not associated.
    static func wifiDetail(_ wifi: WiFiState, showName: Bool, locale: Locale = .autoupdatingCurrent) -> String? {
        guard wifi.rssi != nil || wifi.channel != nil else { return notConnected }
        var parts: [String] = []
        if showName, let ssid = wifi.ssid, !ssid.isEmpty { parts.append(ssid) }
        if let rssi = wifi.rssi { parts.append(signalText(rssi, locale: locale)) }
        if let rate = wifi.transmitRateMbps {
            let number = rate.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
            parts.append(String(localized: "\(number) Mbps", bundle: .module, locale: locale))
        }
        if let channel = wifi.channel { parts.append(channelText(channel, band: wifi.band, locale: locale)) }
        return parts.joined(separator: separator)
    }

    private static var notConnected: String { String(localized: "Not Connected", bundle: .module) }

    private static func row(
        for port: HardwarePort, in snapshot: NetworkSnapshot, usage: NetworkUsage?, showWiFiName: Bool
    ) -> InterfaceRow {
        let record = snapshot.interfaces.first { $0.name == port.bsdName }
        let wifi = port.kind == .wifi ? snapshot.wifi.flatMap { $0.interfaceName == port.bsdName ? $0 : nil } : nil
        let state: InterfaceRow.State
        if let wifi, !wifi.isPoweredOn {
            state = .off
        } else if let record, record.isUp, record.isRunning, !(record.ipv4.isEmpty && record.ipv6.isEmpty) {
            state = .connected(
                rate: usage?.interfaces.first { $0.name == port.bsdName },
                address: preferredAddress(ipv4: record.ipv4, ipv6: record.ipv6))
        } else {
            state = .notConnected
        }
        let detail = state == .off ? nil : wifi.flatMap { wifiDetail($0, showName: showWiFiName) }
        return InterfaceRow(
            id: port.bsdName, displayName: port.displayName, kind: port.kind, state: state,
            wifiDetail: detail)
    }

    /// 0 for the connected primary interface, 1 for other connected ones, 2 for the rest.
    private static func rank(_ row: InterfaceRow, primary: String?) -> Int {
        guard row.isConnected else { return 2 }
        return row.id == primary ? 0 : 1
    }

    /// Signal strength with a true minus sign, for example "−52 dBm".
    private static func signalText(_ rssi: Int, locale: Locale) -> String {
        let magnitude = abs(rssi).formatted(.number.locale(locale))
        let number = rssi < 0 ? minusSign + magnitude : magnitude
        return String(localized: "\(number) dBm", bundle: .module, locale: locale)
    }

    private static func channelText(_ channel: Int, band: WiFiState.Band?, locale: Locale) -> String {
        guard let band else { return String(localized: "Channel \(channel)", bundle: .module, locale: locale) }
        let bandText: String
        switch band {
        case .ghz2_4: bandText = String(localized: "2.4 GHz", bundle: .module, locale: locale)
        case .ghz5: bandText = String(localized: "5 GHz", bundle: .module, locale: locale)
        case .ghz6: bandText = String(localized: "6 GHz", bundle: .module, locale: locale)
        }
        return String(localized: "Channel \(channel) (\(bandText))", bundle: .module, locale: locale)
    }
}
