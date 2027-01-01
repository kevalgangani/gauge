import AppKit
import Testing

@testable import ClipboardFeature

/// Pins that the colors of collections can be told apart, also by people who see fewer of them.
@MainActor
struct CollectionColorTests {
    /// What remains of red, green and blue with each kind of color blindness, after Machado and others (2009).
    nonisolated private static let kinds: [(name: String, matrix: [[Double]])] = [
        ("all colors", [[1, 0, 0], [0, 1, 0], [0, 0, 1]]),
        (
            "protanopia",
            [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]]
        ),
        (
            "deuteranopia",
            [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]]
        ),
        (
            "tritanopia",
            [[1.255528, -0.076749, -0.178779], [-0.078411, 0.930809, 0.147602], [0.004733, 0.691367, 0.303900]]
        ),
    ]

    /// The color as it is seen, in Oklab, where equal distances look about the same.
    private func seen(_ color: CollectionColor, _ matrix: [[Double]]) throws -> [Double] {
        let color = try #require(color.native.usingColorSpace(.sRGB))
        let light = [color.redComponent, color.greenComponent, color.blueComponent].map {
            $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
        }
        func times(_ rows: [[Double]], _ values: [Double]) -> [Double] {
            rows.map { zip($0, values).map(*).reduce(0, +) }
        }
        let left = times(matrix, light).map { min(max($0, 0), 1) }
        let cones = times(
            [
                [0.4122214708, 0.5363325363, 0.0514459929], [0.2119034982, 0.6806995451, 0.1073969566],
                [0.0883024619, 0.2817188376, 0.6299787005],
            ], left)
        return times(
            [
                [0.2104542553, 0.7936177850, -0.0040720468], [1.9779984951, -2.4285922050, 0.4505937099],
                [0.0259040371, 0.7827717662, -0.8086757660],
            ], cones.map(cbrt))
    }

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func pinkIsNeitherRedNorPurple(
        _ name: NSAppearance.Name
    ) throws {
        var problems: [any Error] = []
        try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
            do {
                for (kind, matrix) in Self.kinds {
                    let pink = try seen(.pink, matrix)
                    for other in CollectionColor.allCases where other != .pink {
                        let distance = try sqrt(
                            zip(pink, seen(other, matrix)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +))
                        let least = [.red, .purple].contains(other) ? 0.12 : 0.05
                        #expect(distance > least, "\(other) with \(kind)")
                    }
                }
            } catch { problems.append(error) }
        }
        #expect(problems.isEmpty)
    }

    /// They are saved.
    @Test func theNamesStay() {
        let names = ["red", "orange", "yellow", "green", "mint", "blue", "purple", "pink"]
        #expect(CollectionColor.allCases.map(\.rawValue) == names)
    }
}
