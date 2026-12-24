import GaugeCore
import GaugeUI
import SwiftUI

/// What can be changed in the Network dropdown: its sections and the colours of its two
/// directions, and the one chart both the graph and the recorded history are drawn from.
enum NetworkDropdown {
    static let trafficID = "traffic"
    static let interfacesID = "interfaces"
    static let addressesID = "addresses"
    static let publicAddressID = "publicAddress"
    static let sessionID = "session"
    static let processesID = "processes"

    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection.overview,
        DropdownSection(
            id: trafficID, title: LocalizedStringResource("Usage history", bundle: .networkFeature),
            isInCombined: true),
        DropdownSection(id: interfacesID, title: LocalizedStringResource("Interfaces", bundle: .networkFeature)),
        DropdownSection(id: addressesID, title: LocalizedStringResource("Addresses", bundle: .networkFeature)),
        DropdownSection(
            id: publicAddressID, title: LocalizedStringResource("Public address", bundle: .networkFeature)),
        DropdownSection(id: sessionID, title: LocalizedStringResource("This session", bundle: .networkFeature)),
        DropdownSection(
            id: processesID, title: LocalizedStringResource("Top processes", bundle: .networkFeature),
            isInCombined: true),
        DropdownSection.apps,
    ]

    /// Every Mac has all of these; the public address only when it may be asked for.
    static func present(showsPublicAddress: Bool) -> Set<String> {
        let ids = Set(sections.map(\.id))
        return showsPublicAddress ? ids : ids.subtracting([publicAddressID])
    }

    /// Downloads, wherever they are drawn.
    static let download = DropdownColorWell(
        id: "download", title: LocalizedStringResource("Download", bundle: .networkFeature),
        defaultColor: GaugeColor.download)
    /// Uploads, wherever they are drawn.
    static let upload = DropdownColorWell(
        id: "upload", title: LocalizedStringResource("Upload", bundle: .networkFeature),
        defaultColor: GaugeColor.upload)

    /// Every colour Settings offers.
    static let colorWells = [download, upload, .sectionTitles]

    /// Download and upload in every range: Down above the line and Up below it, or both from the
    /// bottom with Up drawn over Down.
    @MainActor static func chart(layout: TrafficGraphLayout, options: RateFormatOptions) -> HistoryChartSpec {
        let download = HistoryLine(
            seriesKey: NetworkMonitor.downloadSeriesKey,
            label: LocalizedStringResource("Down", bundle: .networkFeature),
            color: download.defaultColor, wellID: download.id)
        let upload = HistoryLine(
            seriesKey: NetworkMonitor.uploadSeriesKey,
            label: LocalizedStringResource("Up", bundle: .networkFeature),
            color: upload.defaultColor, wellID: upload.id)
        return HistoryChartSpec(
            id: NetworkMonitor.id.rawValue, title: NetworkMonitor.displayName,
            layout: layout == .centred ? .mirrored(up: download, down: upload) : .lines([download, upload]),
            scale: .peak(floor: NetworkModel.chartFloor), format: { RateFormat.rate($0, options: options) })
    }

    /// The Network dropdown's customization, read from `settings`, with an empty apps row.
    @MainActor static func customization(
        settings: SettingsStore, preferences: NetworkPreferences
    ) -> DropdownCustomization {
        DropdownCustomization(
            featureID: NetworkMonitor.id, sections: sections, colorWells: colorWells, defaultApps: [],
            settings: settings,
            present: { present(showsPublicAddress: preferences.showPublicAddress) })
    }
}
