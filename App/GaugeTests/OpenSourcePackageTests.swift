import Foundation
import Testing

@testable import Gauge

/// Pins that About lists every package that is in the app, with the licence of the version in use.
@Suite struct OpenSourcePackageTests {
    /// Packages that are fetched with the others and not in the app: `sensor-probe`'s.
    private static let onlyInTools: Set<String> = ["swift-argument-parser"]
    /// What isn't a package: `GaugeIcon.outlines` has Lucide's drawings.
    private static let onlyInSources: Set<String> = ["lucide"]

    private static func pins() throws -> [PackagePin] {
        let app = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let file = app.appending(path: "Gauge.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
        return try JSONDecoder().decode(PackagePins.self, from: Data(contentsOf: file)).pins
    }

    /// The package's files as Xcode fetched them for this build, beside its products.
    private static func files(of pin: PackagePin) throws -> (names: [String], folder: URL) {
        var build = Bundle.main.bundleURL
        // Gauge.app, Debug, Products, Build.
        for _ in 0..<4 { build.deleteLastPathComponent() }
        let folder = build.appending(path: "SourcePackages/checkouts/\(pin.location.lastPathComponent)")
        return (try FileManager.default.contentsOfDirectory(atPath: folder.path()), folder)
    }

    @Test func everyPackageInTheAppIsListed() throws {
        let packages = Set(try Self.pins().map(\.identity)).subtracting(Self.onlyInTools)
        let listed = Set(OpenSourcePackage.all.map(\.id)).subtracting(Self.onlyInSources)
        #expect(
            listed == packages,
            "Add it to OpenSourcePackage.all, and its licence as OpenSource/Licences/licence-<identity>.txt.")
        #expect(OpenSourcePackage.all.count == Set(OpenSourcePackage.all.map(\.id)).count)
    }

    /// After an update too: the text in the app is the one that comes with the version it is built with.
    @Test func eachLicenceIsThatOfTheVersionInUse() throws {
        for pin in try Self.pins() where !Self.onlyInTools.contains(pin.identity) {
            let package = try #require(OpenSourcePackage.all.first { $0.id == pin.identity })
            #expect(package.page == pin.location)
            let (names, folder) = try Self.files(of: pin)
            let licences = names.filter { $0.lowercased().hasPrefix("licen") }
            #expect(licences.count == 1, "\(licences) of \(package.name)")
            let text = try String(contentsOf: folder.appending(path: try #require(licences.first)), encoding: .utf8)
            #expect(!text.isEmpty && package.licenceText == text, "\(package.name)")
            // The Apache licence asks for this file to come along, where a package has one.
            #expect(!names.contains { $0.lowercased().hasPrefix("notice") }, "\(package.name)")
        }
    }

    /// Our own sources have the same notice above the drawings.
    @Test func lucidesLicenceNamesFeatherToo() throws {
        let text = try #require(OpenSourcePackage.all.first { $0.id == "lucide" }).licenceText
        for part in ["ISC License", "Lucide Icons and Contributors", "derived from the Feather project", "Cole Bemis"] {
            #expect(text.contains(part), "\(part)")
        }
    }
}

/// What Xcode has settled on, in `Package.resolved`.
private struct PackagePins: Decodable {
    let pins: [PackagePin]
}

private struct PackagePin: Decodable {
    let identity: String
    let location: URL
}
