import Darwin
import Foundation
import os

/// Asks the system for the addresses of a host.
enum HostLookup {
    /// Threads of its own, as a lookup holds one for as long as it takes. More than four wait for each other.
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Gauge.HostLookup"
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .utility
        return queue
    }()

    /// The addresses of `host`, IPv4 and IPv6, as text. None if there are none, if it takes longer than `limit`, or
    /// if the task is cancelled.
    ///
    /// A lookup can't be stopped. One that is too late goes on by itself, and its answer is dropped.
    static func addresses(
        of host: String, limit: Duration = .seconds(5),
        look: @escaping @Sendable (String) -> [String] = { systemAddresses(of: $0) }
    ) async -> [String] {
        let answer = HostAnswer()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                answer.wait(continuation)
                queue.addOperation { if !answer.isGiven { answer.give(look(host)) } }
                let seconds = limit / .seconds(1)
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) { answer.give([]) }
            }
        } onCancel: {
            answer.give([])
        }
    }

    /// Blocks until the system has an answer.
    private static func systemAddresses(of host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }
        var addresses: [String] = []
        var next = list
        while let entry = next?.pointee {
            var text = [UInt8](repeating: 0, count: Int(NI_MAXHOST))
            let failure = text.withUnsafeMutableBytes { buffer in
                getnameinfo(
                    entry.ai_addr, entry.ai_addrlen, buffer.baseAddress?.assumingMemoryBound(to: CChar.self),
                    socklen_t(buffer.count), nil, 0, NI_NUMERICHOST)
            }
            // One that can't be read stays in the list, as an empty text, and makes the host refused.
            addresses.append(failure == 0 ? String(bytes: text.prefix { $0 != 0 }, encoding: .utf8) ?? "" : "")
            next = entry.ai_next
        }
        return addresses
    }
}

/// Passes on the first answer, whether it comes before or after somebody waits for it.
private final class HostAnswer: Sendable {
    private struct State {
        var given: [String]?
        var waiting: CheckedContinuation<[String], Never>?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    var isGiven: Bool { state.withLock { $0.given != nil } }

    func wait(_ continuation: CheckedContinuation<[String], Never>) {
        let given = state.withLock { state in
            if state.given == nil { state.waiting = continuation }
            return state.given
        }
        if let given { continuation.resume(returning: given) }
    }

    func give(_ addresses: [String]) {
        let waiting = state.withLock { state -> CheckedContinuation<[String], Never>? in
            guard state.given == nil else { return nil }
            state.given = addresses
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume(returning: addresses)
    }
}
