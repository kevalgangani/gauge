import Darwin
import Testing

/// Expects that the time `body` takes grows with the size and not with its square, by comparing two sizes.
///
/// Only the time this thread has the processor counts, not the time it waits for it on a busy Mac. The cores aren't
/// equally fast, so the shortest times are compared: a small size on a slow core would hide any growth. Sizes far
/// apart show it better, where the steps that take long are few.
func expectLinearTime(
    small: Int, large: Int, sourceLocation: SourceLocation = #_sourceLocation, _ body: (Int) throws -> Void
) rethrows {
    func time(_ size: Int) throws -> Double {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        try body(size)
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
    }
    var (first, second) = (Double.infinity, Double.infinity)
    for _ in 0..<10 {
        for _ in 0..<5 { first = min(first, try time(small)) }
        second = min(second, try time(large))
        // Between growing with the size and with its square. Less than a millisecond is too short to compare.
        if second / max(first, 1_000_000) < Double(large) / Double(small) * 2.5 { return }
    }
    let ratio = second / first
    Issue.record("\(large / small) times the size took \(ratio) times as long", sourceLocation: sourceLocation)
}
