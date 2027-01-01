import Foundation

/// Lets one thing be done at a time. Of those that wait, the one with the latest date is next.
actor PictureQueue {
    private var isBusy = false
    private var waiting: [(date: Date, continuation: CheckedContinuation<Void, Never>)] = []

    /// Runs `body` when its turn comes, also if the task was cancelled by then.
    func run<Result: Sendable>(_ date: Date, _ body: @Sendable () async -> Result) async -> Result {
        if isBusy { await withCheckedContinuation { waiting.append((date, $0)) } }
        isBusy = true
        defer { end() }
        return await body()
    }

    /// Lets the next one begin. It stays busy for that, so none gets between.
    private func end() {
        var next: Int?
        for index in waiting.indices where next.map({ waiting[index].date > waiting[$0].date }) ?? true { next = index }
        if let next { waiting.remove(at: next).continuation.resume() } else { isBusy = false }
    }
}
