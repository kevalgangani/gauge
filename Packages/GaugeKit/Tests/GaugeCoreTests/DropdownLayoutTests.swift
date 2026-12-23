import Foundation
import GaugeTestSupport
import Testing

@testable import GaugeCore

/// Pins how a saved dropdown layout merges with a feature's current sections, and how the
/// layout, colours and apps row are saved.
@Suite @MainActor struct DropdownLayoutTests {
    private let defaultsList = [
        DropdownSectionDefault(id: "graph"),
        DropdownSectionDefault(id: "cores"),
        DropdownSectionDefault(id: "extra", isShownByDefault: false),
        DropdownSectionDefault(id: "apps"),
    ]

    @Test func nothingSavedGivesTheDefaultOrderAndVisibility() {
        let merged = DropdownLayout.merge(order: nil, hidden: [], sections: defaultsList)
        #expect(merged.map(\.id) == ["graph", "cores", "extra", "apps"])
        #expect(merged.map(\.isShown) == [true, true, false, true])
        #expect(DropdownLayout.visibleIDs(merged) == ["graph", "cores", "apps"])
    }

    @Test func savedOrderAndHiddenSetApply() {
        let merged = DropdownLayout.merge(
            order: ["apps", "extra", "cores", "graph"], hidden: ["cores"], sections: defaultsList)
        #expect(merged.map(\.id) == ["apps", "extra", "cores", "graph"])
        #expect(DropdownLayout.visibleIDs(merged) == ["apps", "extra", "graph"])
    }

    @Test func unknownAndRepeatedIDsAreDropped() {
        let merged = DropdownLayout.merge(
            order: ["gone", "cores", "cores", "graph", "extra", "apps"], hidden: ["gone"], sections: defaultsList)
        #expect(merged.map(\.id) == ["cores", "graph", "extra", "apps"])
    }

    @Test func aNewSectionAppearsAfterItsDefaultPredecessor() {
        // Saved before "cores" and "extra" existed, with the graph moved below the apps.
        let merged = DropdownLayout.merge(order: ["apps", "graph"], hidden: [], sections: defaultsList)
        #expect(merged.map(\.id) == ["apps", "graph", "cores", "extra"])
        #expect(merged.first { $0.id == "extra" }?.isShown == false)
    }

    @Test func aNewFirstSectionGoesFirst() {
        let merged = DropdownLayout.merge(order: ["cores", "apps"], hidden: [], sections: defaultsList)
        #expect(merged.map(\.id) == ["graph", "cores", "extra", "apps"])
    }

    @Test func layoutRoundTripsThroughTheStore() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        #expect(
            s.dropdownSections(featureID: "cpu", sections: defaultsList).map(\.id) == [
                "graph", "cores", "extra", "apps",
            ])
        let edited = [
            DropdownSectionState(id: "cores", isShown: false), DropdownSectionState(id: "graph", isShown: true),
            DropdownSectionState(id: "extra", isShown: true), DropdownSectionState(id: "apps", isShown: true),
        ]
        s.setDropdownSections(edited, featureID: "cpu", sections: defaultsList)
        #expect(SettingsStore(defaults: d).dropdownSections(featureID: "cpu", sections: defaultsList) == edited)
        #expect(d.stringArray(forKey: "dropdown.cpu.sections") == ["cores", "graph", "extra", "apps"])
        #expect(d.stringArray(forKey: "dropdown.cpu.hidden") == ["cores"])
    }

    @Test func aSectionWithItsOwnKeyKeepsItsShownFlagThere() throws {
        let (d, _) = try testDefaults()
        let sections = [
            DropdownSectionDefault(id: "disks"),
            DropdownSectionDefault(id: "notMounted", isShownByDefault: false, visibilityKey: "disk.showNotMounted"),
        ]
        d.set(true, forKey: "disk.showNotMounted")
        let s = SettingsStore(defaults: d)
        #expect(s.dropdownSections(featureID: "disk", sections: sections).map(\.isShown) == [true, true])
        s.setDropdownSections(
            [DropdownSectionState(id: "notMounted", isShown: false), DropdownSectionState(id: "disks", isShown: true)],
            featureID: "disk", sections: sections)
        #expect(d.object(forKey: "disk.showNotMounted") as? Bool == false)
        #expect(s.dropdownSections(featureID: "disk", sections: sections).map(\.id) == ["notMounted", "disks"])
        s.setDropdownSectionShown(true, sectionID: "notMounted", featureID: "disk", sections: sections)
        #expect(d.object(forKey: "disk.showNotMounted") as? Bool == true)
    }

    @Test func colourOverridesAreSavedAsHexAndRemovedWhenCleared() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        #expect(s.dropdownColor(featureID: "cpu", wellID: "user") == nil)
        s.setDropdownColor(RGBAColor(red: 1, green: 0, blue: 0), featureID: "cpu", wellID: "user")
        #expect(d.string(forKey: "dropdown.cpu.color.user") == "#FF0000FF")
        #expect(s.dropdownColor(featureID: "cpu", wellID: "user") == RGBAColor(red: 1, green: 0, blue: 0))
        s.setDropdownColor(nil, featureID: "cpu", wellID: "user")
        #expect(d.object(forKey: "dropdown.cpu.color.user") == nil)
    }

    @Test func appsRowIsNilUntilSavedThenKeepsItsOrder() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        #expect(s.dropdownApps(featureID: "cpu") == nil)
        s.setDropdownApps(["com.b", "com.a", "com.b"], featureID: "cpu")
        #expect(s.dropdownApps(featureID: "cpu") == ["com.b", "com.a"])
        s.setDropdownApps([], featureID: "cpu")
        #expect(s.dropdownApps(featureID: "cpu") == [])
    }
}
