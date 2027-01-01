import Darwin
import Testing

/// Expects that the time `body` takes grows with the size and not with its square, by comparing two sizes.
///
/// Only the time this thread has the processor counts, not the time it waits for it on a busy Mac. The cores aren't
/// equally fast, so there are a few attempts.
func expectLinearTime(
    small: Int, large: Int, sourceLocation: SourceLocation = #_sourceLocation, _ body: (Int) throws -> Void
) rethrows {
    func time(_ size: Int) throws -> Double {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        try body(size)
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
    }
    var ratios: [Double] = []
    for _ in 0..<10 {
        // Less than a millisecond is too short to compare.
        let first = max(try time(small), 1_000_000)
        let ratio = try time(large) / first
        // Between growing with the size and with its square.
        if ratio < Double(large) / Double(small) * 2.5 { return }
        ratios.append(ratio)
    }
    Issue.record("\(large / small) times the size took \(ratios) times as long", sourceLocation: sourceLocation)
}
