import Darwin

/// How long `body` keeps the processor busy, without the wait for it on a busy Mac. Only this thread counts, so what
/// `body` has others do, or waits for, doesn't.
func processorTime(of body: () throws -> Void) rethrows -> Duration {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try body()
    return .nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
}
