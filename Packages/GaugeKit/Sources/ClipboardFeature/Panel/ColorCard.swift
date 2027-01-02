import SwiftUI

/// A color, with its code on it.
struct ColorCard: View {
    let code: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let swatch = Swatch(code)
        ZStack(alignment: .bottomLeading) {
            swatch?.color
            Text(verbatim: code)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(swatch?.isDark(over: scheme == .dark ? 0.15 : 1) == true ? .white : .black)
                .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// A color from its code, `#RRGGBB` or `#RRGGBBAA`.
struct Swatch {
    /// Red, green, blue and how opaque it is, from 0 to 1.
    private let parts: [Double]

    init?(_ code: String) {
        let digits = code.dropFirst()
        guard code.first == "#", [6, 8].contains(digits.count), let value = UInt32(digits, radix: 16) else {
            return nil
        }
        let all = digits.count == 6 ? value << 8 | 0xFF : value
        parts = [24, 16, 8, 0].map { Double(all >> $0 & 0xFF) / 255 }
    }

    var color: Color { Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2], opacity: parts[3]) }

    /// Whether white can be read on it, when it lies on a gray from 0, black, to 1, white.
    func isDark(over ground: Double) -> Bool {
        let light = parts[..<3].map { part in
            let mixed = part * parts[3] + ground * (1 - parts[3])
            return mixed <= 0.04045 ? mixed / 12.92 : pow((mixed + 0.055) / 1.055, 2.4)
        }
        // The contrast that large letters need, by WCAG.
        return 1.05 / (0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2] + 0.05) >= 3
    }
}
