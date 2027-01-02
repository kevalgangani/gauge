import Foundation
import Testing

@testable import BatteryFeature
@testable import BluetoothFeature
@testable import CPUFeature
@testable import ClipboardFeature
@testable import ClockFeature
@testable import CopyTextFeature
@testable import DiskFeature
@testable import GPUFeature
@testable import GaugeUI
@testable import KeepAwakeFeature
@testable import MemoryFeature
@testable import NetworkFeature
@testable import SensorsFeature
@testable import SoundFeature
@testable import SwitcherFeature

/// Every module's texts in a language other than English, with a translation made up for the test: each
/// catalog gets German that is its key in brackets, compiled as a build compiles it and laid into a copy
/// of the bundle the module reads its texts from.
struct OtherLanguageTests {
    private static let german = Locale(identifier: "de")

    private static var modules: [(name: String, bundle: LocalizedStringResource.BundleDescription)] {
        [
            ("BatteryFeature", .batteryFeature), ("BluetoothFeature", .bluetoothFeature),
            ("CPUFeature", .cpuFeature), ("ClockFeature", .clockFeature), ("DiskFeature", .diskFeature),
            ("GPUFeature", .gpuFeature), ("GaugeUI", .gaugeUI), ("KeepAwakeFeature", .keepAwakeFeature),
            ("MemoryFeature", .memoryFeature), ("NetworkFeature", .networkFeature),
            ("SensorsFeature", .sensorsFeature), ("SoundFeature", .soundFeature),
            ("SwitcherFeature", .switcherFeature), ("CopyTextFeature", .copyTextFeature),
            ("ClipboardFeature", .clipboardFeature),
        ]
    }

    private static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent().appending(path: "../../Sources").standardizedFileURL

    @Test func everyModuleWithACatalogIsChecked() throws {
        let withCatalog = try FileManager.default.contentsOfDirectory(atPath: Self.sources.path()).filter {
            FileManager.default.fileExists(atPath: Self.catalog(of: $0).path())
        }
        // GaugeCore's bundle has no name of its own to ask for; its texts are checked beside GaugeUI's.
        #expect(Set(withCatalog) == Set(Self.modules.map(\.name) + ["GaugeCore"]))
    }

    @Test func everyModuleFindsItsTextsInAnotherLanguage() throws {
        let scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        var bundles: [(name: String, url: URL)] = []
        for module in Self.modules {
            guard case .atURL(let url) = module.bundle else {
                Issue.record("\(module.name) doesn't name its bundle by where it is")
                continue
            }
            bundles.append((module.name, url))
        }
        let gaugeUI = try #require(bundles.first { $0.name == "GaugeUI" }?.url)
        bundles.append(("GaugeCore", gaugeUI.deletingLastPathComponent().appending(path: "GaugeKit_GaugeCore.bundle")))

        for (name, url) in bundles {
            #expect(url.lastPathComponent == "GaugeKit_\(name).bundle")
            let (translated, key) = try Self.translatedCopy(of: url, module: name, in: scratch)
            let resource = LocalizedStringResource(
                String.LocalizationValue(key), locale: Self.german, bundle: .atURL(translated))
            #expect(String(localized: resource) == "[de \(key)]", "\(name)")
            // English stays as it is, also in a bundle that has no English folder.
            let english = LocalizedStringResource(
                String.LocalizationValue(key), locale: Locale(identifier: "en"), bundle: .atURL(translated))
            #expect(String(localized: english) == key, "\(name)")
        }
    }

    @Test func aCountTakesTheOtherLanguagesPluralForm() throws {
        let scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        guard case .atURL(let url) = LocalizedStringResource.BundleDescription.bluetoothFeature else { return }
        let (translated, _) = try Self.translatedCopy(of: url, module: "BluetoothFeature", in: scratch)
        for (count, expected) in [(1, "[de one 1]"), (3, "[de other 3]")] {
            let resource = LocalizedStringResource(
                "\(count) devices", locale: Self.german, bundle: .atURL(translated))
            #expect(String(localized: resource) == expected)
        }
    }

    private static func catalog(of module: String) -> URL {
        sources.appending(path: "\(module)/Resources/Localizable.xcstrings")
    }

    /// A copy of the module's bundle that also has the made-up German, and a plain key to look up in it.
    private static func translatedCopy(of bundle: URL, module: String, in scratch: URL) throws -> (URL, String) {
        let folder = scratch.appending(path: module)
        let copy = folder.appending(path: bundle.lastPathComponent)
        let compiled = folder.appending(path: "compiled")
        try FileManager.default.createDirectory(at: compiled, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: bundle, to: copy)

        var data = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: catalog(of: module))) as? [String: Any])
        var strings = try #require(data["strings"] as? [String: [String: Any]])
        var plain: [String] = []
        for (key, entry) in strings where entry["shouldTranslate"] as? Bool != false {
            var localizations = entry["localizations"] as? [String: Any] ?? [:]
            let english = localizations["en"] as? [String: Any]
            if english?["substitutions"] != nil { continue }
            if english?["variations"] != nil {
                localizations["de"] = [
                    "variations": ["plural": ["one": unit("[de one %lld]"), "other": unit("[de other %lld]")]]
                ]
            } else {
                localizations["de"] = unit("[de \(key)]")
                if !key.contains("%") { plain.append(key) }
            }
            strings[key]?["localizations"] = localizations
        }
        data["strings"] = strings
        let catalog = folder.appending(path: "Localizable.xcstrings")
        try JSONSerialization.data(withJSONObject: data).write(to: catalog)

        let compiler = Process()
        compiler.executableURL = URL(filePath: "/usr/bin/xcrun")
        compiler.arguments = [
            "xcstringstool", "compile", "--language", "de", "--output-directory", compiled.path(), catalog.path(),
        ]
        try compiler.run()
        compiler.waitUntilExit()
        #expect(compiler.terminationStatus == 0, "\(module)'s catalog didn't compile")
        // A bundle whose English is all in the keys has no folder for it yet.
        let resources = copy.appending(path: "Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        // The made-up German takes the place of the real one, which the built bundle has.
        let german = resources.appending(path: "de.lproj")
        if FileManager.default.fileExists(atPath: german.path()) { try FileManager.default.removeItem(at: german) }
        try FileManager.default.copyItem(at: compiled.appending(path: "de.lproj"), to: german)
        return (copy, try #require(plain.min()))
    }

    private static func unit(_ value: String) -> [String: Any] {
        ["stringUnit": ["state": "translated", "value": value]]
    }
}
