import Foundation

/// Another project's work that is in the app, with the licence that asks to come with it.
///
/// What only tools and tests use isn't here. `OpenSourcePackageTests` fails for a package that the app
/// takes in and this list lacks, and for a licence that isn't the one of the version in use.
struct OpenSourcePackage: Identifiable {
    /// The package's name in `Package.resolved`, and in the name of the file with its licence.
    let id: String
    /// Its own name, the same in every language.
    let name: String
    /// What Gauge uses it for.
    let purpose: LocalizedStringResource
    /// The licences' own names, the same in every language: first the package's, then those of what it
    /// contains by others.
    let licences: [String]
    let page: URL?

    static let all: [OpenSourcePackage] = [
        OpenSourcePackage(
            id: "keyboardshortcuts",
            name: "KeyboardShortcuts",
            purpose: "Lets you set keyboard shortcuts.",
            licences: ["MIT"],
            page: URL(string: "https://github.com/sindresorhus/KeyboardShortcuts")),
        // No package: `GaugeIcon.outlines` has the drawings, a few of which come from Feather.
        OpenSourcePackage(
            id: "lucide",
            name: "Lucide",  // not a text: its own name.
            purpose: "Icons in the menu bar and in Settings.",
            licences: ["ISC", "MIT"],
            page: URL(string: "https://lucide.dev")),
        OpenSourcePackage(
            id: "sparkle",
            name: "Sparkle",  // not a text: its own name.
            purpose: "Finds and installs updates.",
            licences: ["MIT", "BSD", "zlib"],
            page: URL(string: "https://github.com/sparkle-project/Sparkle")),
        OpenSourcePackage(
            id: "swift-collections",
            name: "Swift Collections",  // not a text: its own name.
            purpose: "Holds the latest readings for graphs.",
            licences: ["Apache 2.0"],  // not a text: its own name.
            page: URL(string: "https://github.com/apple/swift-collections")),
    ]

    /// The licence, word for word as it comes with the version in the app.
    var licenceText: String {
        guard let file = Bundle.main.url(forResource: "licence-\(id)", withExtension: "txt") else { return "" }
        return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    }
}
