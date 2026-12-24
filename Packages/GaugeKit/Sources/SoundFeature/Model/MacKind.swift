import SwiftUI
import SystemKit
import UniformTypeIdentifiers

/// What kind of Mac this is, to draw its own speakers as macOS's Sound menu does: as the Mac.
enum MacKind {
    case laptop, iMac, mini, studio, tower

    /// The kind of the Mac with the model code `model`, such as "Mac16,5". The code alone doesn't say it,
    /// but macOS knows every Mac it runs on. Nil for a virtual one, or without a code.
    init?(model: String?) {
        guard let model, !model.isEmpty else { return nil }
        let code = UTTagClass(rawValue: "com.apple.device-model-code")
        let types = UTType.types(tag: model, tagClass: code, conformingTo: nil).filter { !$0.isDynamic }
        let names = Set(types.flatMap { [$0] + $0.supertypes }.map(\.identifier))
        let kinds: [(name: String, kind: Self)] = [
            ("com.apple.mac.laptop", .laptop), ("com.apple.imac", .iMac), ("com.apple.macmini", .mini),
            ("com.apple.macstudio", .studio), ("com.apple.macpro", .tower),
        ]
        guard let found = kinds.first(where: { names.contains($0.name) }) else { return nil }
        self = found.kind
    }

    /// Its SF Symbol.
    var symbol: String {
        switch self {
        case .laptop: "laptopcomputer"
        case .iMac: "desktopcomputer"
        case .mini: "macmini"
        case .studio: "macstudio"
        case .tower: "macpro.gen3"
        }
    }

    /// This Mac.
    static let current = MacKind(model: HardwareModel.identifier())
}

extension EnvironmentValues {
    /// The Mac whose speakers are drawn; pictures and tests set another than this one.
    @Entry var macKind = MacKind.current
}
