import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import Gauge

/// Opens the popovers of the Combined page from the app's own Settings window. A popover and the rows of a
/// list don't always get the environment of the view they belong to, and one that is missing ends the app,
/// so nothing is added by hand here.
@MainActor
@Suite(.serialized)
struct CombinedSettingsWindowTests {
    @Test func itsPopoversHaveWhatTheyNeed() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let restore = showReadings([CombinedEntry(templateID: "cpu", style: .labelValue)], in: model)
        let before = model.destination
        defer {
            model.destination = before
            restore()
        }
        model.destination = .combined
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        let root = AccessibilityElement(of: try #require(window.contentView))
        let item = try #require(model.combined.addable.first?.items.first)
        for (button, content) in [(" Options", "Colour"), ("Add Reading", String(localized: item.title))] {
            let find = { root.all.first { $0.label.hasSuffix(button) && $0.canBePressed } }
            #expect(await waitUntil { find() != nil })
            let popover = try await OpenedPopover.window(over: window) { try #require(find()).press() }
            let opened = AccessibilityElement(of: try #require(popover.contentView))
            #expect(await waitUntil { opened.all.contains { [$0.label, $0.text].contains(content) } }, "\(button)")
            if button == "Add Reading" {
                #expect(popover.contentView?.firstTable?.numberOfRows == model.combined.addable.count)
            }
            popover.close()
            #expect(await waitUntil { !popover.isVisible })
        }
    }

    /// With the modules' real names. Longer ones, as in German, may take fewer.
    @Test func theModulesStandInThreeColumns() async throws {
        let model = try #require(HostApp.delegate).settingsModel
        let before = model.destination
        defer { model.destination = before }
        model.destination = .combined
        let window = try await HostApp.openSettings()
        defer { window.close() }
        window.alphaValue = 0
        let root = AccessibilityElement(of: try #require(window.contentView))
        let names = model.combined.dropdownRows.map { String(localized: type(of: $0).displayName) }
        try #require(names.count > 6)
        let rows = {
            root.all.filter { names.contains($0.label) && $0.role == NSAccessibility.Role.group.rawValue }
        }
        #expect(await waitUntil { rows().count == names.count })
        #expect(rows().map(\.label) == names)
        #expect(Set(rows().map { $0.frame.minX.rounded() }).count == 3)
    }

    /// Lists `entries` without writing them anywhere: as defaults of this run alone. Returns what takes
    /// them back.
    private func showReadings(_ entries: [CombinedEntry], in model: SettingsModel) -> () -> Void {
        let defaults = UserDefaults.standard
        let registered = defaults.volatileDomain(forName: UserDefaults.registrationDomain)
        defaults.register(defaults: ["combined.entries": entries.map(\.id)])
        model.combined.reload()
        return {
            defaults.setVolatileDomain(registered, forName: UserDefaults.registrationDomain)
            model.combined.reload()
        }
    }
}
