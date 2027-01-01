import Testing

/// Expects that the time `body` takes grows with the size and not with its square, by comparing two sizes on this Mac
/// as it is now. A busy Mac can slow one of them down, so there are a few attempts.
func expectLinearTime(
    small: Int, large: Int, sourceLocation: SourceLocation = #_sourceLocation, _ body: (Int) async throws -> Void
) async throws {
    let clock = ContinuousClock()
    var ratios: [Double] = []
    for _ in 0..<6 {
        let first = try await clock.measure { try await body(small) }
        let second = try await clock.measure { try await body(large) }
        // Halfway between growing with the size and with its square. Less than this is too short to compare.
        let size = Double(large) / Double(small)
        let ratio = second / max(first, .milliseconds(1))
        if ratio < size * 2.5 { return }
        ratios.append(ratio)
    }
    Issue.record("\(large / small) times the size took \(ratios) times as long", sourceLocation: sourceLocation)
}
