import AppKit
import SwiftUI

/// How the colors of collections look, and what they are called.
extension CollectionColor {
    /// The system's color of that name, except for pink.
    var native: NSColor {
        switch self {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .mint: .systemMint
        case .blue: .systemBlue
        case .purple: .systemPurple
        // The system's pink is nearly its red, and the same to some.
        case .pink: NSColor(srgbRed: 245 / 255, green: 145 / 255, blue: 235 / 255, alpha: 1)
        }
    }

    var name: LocalizedStringResource {
        switch self {
        case .red: LocalizedStringResource("Red", bundle: .clipboardFeature)
        case .orange: LocalizedStringResource("Orange", bundle: .clipboardFeature)
        case .yellow: LocalizedStringResource("Yellow", bundle: .clipboardFeature)
        case .green: LocalizedStringResource("Green", bundle: .clipboardFeature)
        case .mint: LocalizedStringResource("Mint", bundle: .clipboardFeature)
        case .blue: LocalizedStringResource("Blue", bundle: .clipboardFeature)
        case .purple: LocalizedStringResource("Purple", bundle: .clipboardFeature)
        case .pink: LocalizedStringResource("Pink", bundle: .clipboardFeature)
        }
    }

    /// A dot of it for a menu, where macOS draws symbols in one color unless they bring their own.
    var dot: NSImage? {
        let image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [native]))
        image?.isTemplate = false
        return image
    }
}

/// The colors to choose from, each with its dot, for the pop-up button of the panel's dialog and that of Settings.
struct CollectionColorChoices: View {
    var body: some View {
        ForEach(CollectionColor.allCases, id: \.self) { choice in
            Label {
                Text(choice.name)
            } icon: {
                if let dot = choice.dot { Image(nsImage: dot) }
            }
            .tag(choice)
        }
        // Said so, as macOS 27 leaves pictures out of menus otherwise.
        .labelStyle(.titleAndIcon)
    }
}
