import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import GaugeFeatures

/// Opens the dropdown of every module as the app does, for somebody who never changed anything, on a Mac
/// where all can be read, and names each section that shows.
///
/// What is saved and offered can be right and a section still be missing, because nothing reads what it
/// shows. So nothing is read here but by the modules themselves, once they are started and told.
@Suite(.serialized) @MainActor struct OpenedDropdownsTests {
    /// The sections by the name VoiceOver reads, top to bottom: the ones that 1.7.0 showed by default, in
    /// the order of the redesign, and the new ones. Of a line of another module, all it says.
    private static let sections: [(module: FeatureID, names: [String])] = [
        ("cpu", ["Usage history", "GPU, 17%", "Cores", "Load average", "Top processes", "App shortcuts"]),
        ("gpu", ["Usage history", "App shortcuts"]),
        ("memory", ["Usage history", "Breakdown", "Pages", "Top processes", "App shortcuts"]),
        ("sensors", ["Temperature history", "Fan history", "Fans", "Temperatures"]),
        ("network", ["Usage history", "Interfaces", "Addresses", "This session", "Top processes"]),
        ("disk", ["Activity", "Disks", "App shortcuts"]),
        ("battery", ["Charge history", "Health", "Power", "Energy use", "Bluetooth, 2 devices"]),
        ("bluetooth", ["AirPods Pro, Connected", "Magic Mouse, Connected"]),
        ("sound", ["App volume", "Microphone", "App shortcuts"]),
        ("keepAwake", []),
        ("clock", ["December 2026", "World clocks"]),
    ]

    @Test func everySectionIsThere() async throws {
        let modules = await MadeUpModules(.starting, samples: 30)
        #expect(Set(Self.sections.map(\.module)) == Set(FeatureRegistry.makeAll().map(\.featureID)))
        for (id, names) in Self.sections {
            let shown = try await sectionsShown(opening: modules[id], of: modules) { $0 == names }
            #expect(shown == names, "\(id.rawValue)")
        }
    }

    /// Opens the dropdown of `feature`, waits until its sections are as `expected`, ten seconds at most, and
    /// closes it again.
    private func sectionsShown(
        opening feature: any Feature, of modules: MadeUpModules, until expected: ([String]) -> Bool
    ) async throws -> [String] {
        let related = feature.relatedModules.map { modules[$0.featureID] }
        let sampler = Sampler(interval: .milliseconds(20))
        for module in [feature] + related { module.start(sampler: sampler) }
        sampler.start()
        feature.detailDidOpen()
        defer {
            feature.detailDidClose()
            sampler.stop()
            for module in [feature] + related { module.stop() }
        }
        let lines = RelatedModulesAction(
            summary: { id in
                modules[id].relatedValue.map {
                    RelatedSummary(title: type(of: modules[id]).displayName, symbolName: "circle", value: $0)
                }
            }, open: { _ in })
        let view = HostedView(feature.detailView.environment(\.relatedModules, lines))
        let names = related.map { String(localized: type(of: $0).displayName) }
        // The first heading is the module's own name.
        func sections(_ elements: [AccessibilityElement]) -> [String] {
            elements.filter { element in
                element.role == "AXHeading" || element.isButton && names.contains { element.spoken.hasPrefix($0) }
            }
            .map(\.spoken).dropFirst().map { $0 }
        }
        return sections(try await view.elements { expected(sections($0)) })
    }
}
