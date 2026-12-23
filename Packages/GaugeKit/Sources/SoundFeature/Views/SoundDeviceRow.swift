import GaugeUI
import SwiftUI
import SystemKit

/// A device to choose, as in Control Center: its symbol, its name and a tick on the one in use.
/// Click to use it.
struct SoundDeviceRow: View {
    /// How large the row is drawn.
    enum Size {
        /// With a round symbol, filled while the device is in use: the outputs and the microphones.
        case regular
        /// With a plain symbol: the outputs an app can play through.
        case compact
    }

    /// The side of the round symbol, and of the buttons in the same column.
    static let iconSize: CGFloat = 26

    let name: String
    /// How it connects, which the symbol shows: read out, and said while the pointer rests on the row.
    let connection: LocalizedStringResource?
    let symbol: String
    let isSelected: Bool
    let size: Size
    let action: () -> Void

    /// A row for `device`.
    init(_ device: AudioDevice, symbol: String, isSelected: Bool, size: Size = .regular, action: @escaping () -> Void) {
        self.init(
            name: device.name, connection: SoundText.connection(device.transport), symbol: symbol,
            isSelected: isSelected, size: size, action: action)
    }

    /// A row named `name`, such as Default Output.
    init(
        name: String, connection: LocalizedStringResource? = nil, symbol: String, isSelected: Bool, size: Size,
        action: @escaping () -> Void
    ) {
        self.name = name
        self.connection = connection
        self.symbol = symbol
        self.isSelected = isSelected
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon.frame(width: Self.iconSize)
                Text(verbatim: name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(size == .regular ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                }
            }
            .padding(.vertical, size == .regular ? 3 : 4)
            .padding(.horizontal, Self.outset)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .highlightsOnHover()
        .padding(.horizontal, -Self.outset)
        .help(connection.map { Text($0) } ?? Text(verbatim: name))
        .accessibilityLabel(spokenName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    /// How far the highlight reaches past the text on both sides.
    private static let outset: CGFloat = 6

    private var spokenName: Text {
        connection.map { Text("\(name), \(String(localized: $0))", bundle: .module) } ?? Text(verbatim: name)
    }

    @ViewBuilder private var icon: some View {
        switch size {
        case .regular:
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: Self.iconSize, height: Self.iconSize)
                .background {
                    Circle().fill(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
                }
        case .compact:
            Image(systemName: symbol).foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
    }
}
