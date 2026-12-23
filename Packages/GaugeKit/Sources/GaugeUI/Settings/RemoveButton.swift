import AppKit
import SwiftUI

/// The red trash button at the end of a row that can be removed from a list.
public struct RemoveButton: View {
    private let name: Text
    private let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// Creates the button. `name` is what it removes, for VoiceOver.
    public init(_ name: Text, action: @escaping () -> Void) {
        self.name = name
        self.action = action
    }

    /// The button.
    public var body: some View {
        Button(role: .destructive, action: action) {
            Image(systemName: "trash").fontWeight(.medium)
        }
        .buttonStyle(.bordered)
        .tint(tint)
        .help(Text("Remove", bundle: .module))
        .accessibilityLabel(Text("Remove \(name)", bundle: .module))
    }

    /// Red, lighter in dark, where macOS's red is dim on the button's dark fill. With Increase
    /// Contrast macOS's own is already as light.
    private var tint: Color {
        colorScheme == .dark && contrast == .standard ? Self.lightRed : .red
    }

    private static let lightRed = Color(
        nsColor: NSColor.systemRed.blended(withFraction: 0.2, of: .white) ?? .systemRed)
}
