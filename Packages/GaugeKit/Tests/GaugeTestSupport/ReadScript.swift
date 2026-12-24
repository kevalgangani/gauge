import os

/// The error of a scripted failure, and of a script that has run out.
public struct ReadFailure: Error {
    public init() {}
}

/// What a made-up reader answers, one read after another. Readers are asked from any thread, so it sits
/// behind a lock.
public struct ReadScript<Value: Sendable>: Sendable {
    private let results: OSAllocatedUnfairLock<[Result<Value, any Error>]>
    private let reads = OSAllocatedUnfairLock(initialState: 0)
    private let repeatsTheLast: Bool

    /// Answers with `results` in order, then every read fails.
    public init(_ results: [Result<Value, any Error>]) {
        self.results = OSAllocatedUnfairLock(initialState: results)
        repeatsTheLast = false
    }

    /// Answers with `values` in order, then with the last one for good. Without any, every read fails.
    public init(values: [Value]) {
        results = OSAllocatedUnfairLock(initialState: values.map(Result.success))
        repeatsTheLast = true
    }

    /// How many reads have been attempted.
    public var readCount: Int { reads.withLock { $0 } }

    /// The next answer.
    public func next() throws -> Value {
        reads.withLock { $0 += 1 }
        let next = results.withLock { left in
            repeatsTheLast && left.count == 1 || left.isEmpty ? left.first : left.removeFirst()
        }
        guard let next else { throw ReadFailure() }
        return try next.get()
    }
}
