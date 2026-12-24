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

    /// The side of the round symbol, and of the buttons in the same column. Odd, as a symbol's sizes are, so
    /// that it stands in the exact middle.
    static let iconSize: CGFloat = 27

    let name: String
    /// How it connects, which the symbol shows: read out, and said while the pointer rests on the row.
    let connection: LocalizedStringResource?
    let symbol: String
    let isSelected: Bool
    let size: Size
    /// Whether the connection is written under the name too.
    private let showsConnection: Bool
    let action: () -> Void

    /// A row for `device`. Where another of `devices` has the same name, how each connects is under it.
    init(
        _ device: AudioDevice, among devices: [AudioDevice] = [], symbol: String, isSelected: Bool,
        size: Size = .regular, action: @escaping () -> Void
    ) {
        self.init(
            name: device.name, connection: SoundText.connection(device.transport),
            showsConnection: devices.contains { $0.uid != device.uid && $0.name == device.name }, symbol: symbol,
            isSelected: isSelected, size: size, action: action)
    }

    /// A row named `name`, such as Default Output.
    init(
        name: String, connection: LocalizedStringResource? = nil, showsConnection: Bool = false, symbol: String,
        isSelected: Bool, size: Size, action: @escaping () -> Void
    ) {
        self.name = name
        self.showsConnection = showsConnection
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
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: name).truncationMode(.middle)
                    if showsConnection, let connection {
                        Text(connection).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(size == .regular ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                }
            }
            .padding(.vertical, size == .regular ? 3 : 4)
            .padding(.horizontal, outset)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .highlightsOnHover()
        .padding(.horizontal, -outset)
        .help(spokenName)
        .accessibilityLabel(spokenName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    /// The outputs an app can play through are listed in its open row.
    private var outset: CGFloat { size == .compact ? RowOutset.insideOpenRow : RowOutset.horizontal }

    private var spokenName: Text {
        connection.map { Text("\(name), \(String(localized: $0))", bundle: .module) } ?? Text(verbatim: name)
    }

    @ViewBuilder private var icon: some View {
        switch size {
        case .regular:
            GaugeSymbol(symbol)
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: Self.iconSize, height: Self.iconSize)
                .background {
                    Circle().fill(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
                }
        case .compact:
            GaugeSymbol(symbol).foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
    }
}
