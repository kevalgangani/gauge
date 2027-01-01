import Foundation
import LinkPresentation

/// Asks macOS for the title of a page, for a site that refuses ``PageFetcher``.
///
/// It gets only an address that ``LinkPolicy`` accepted, and loads only the page: no picture, icon or video that it
/// names, which could be anywhere, in the local network too. What is left, as seen on macOS 27.3 with a site on this
/// Mac:
/// - It follows redirects by itself. Where they lead isn't checked before, only at the end, when the answer of a place
///   that the policy refuses is dropped. So a site can make it ask an address in the local network.
/// - It says that it is the browser or the preview of other companies, so a site can give it another page than others
///   get. It doesn't name Gauge.
/// - It sends the person's languages, and a cookie from a redirect goes back to that site within the same fetch.
@MainActor
enum AppleFetcher {
    private static let timeLimit: TimeInterval = 15

    /// The title at `url`, which the policy accepted, and the address it was at in the end; nil when macOS got
    /// nothing, or when the task is cancelled, which ends the request too.
    static func fetch(_ url: URL) async -> (title: String?, last: URL?)? {
        let provider = LPMetadataProvider()
        provider.timeout = timeLimit
        provider.shouldFetchSubresources = false
        let request = AppleRequest(
            start: { url, answer in
                // This comes on a queue of its own.
                provider.startFetchingMetadata(for: url) { @Sendable metadata, _ in
                    answer(metadata.map { ($0.title, $0.url) })
                }
            }, stop: { provider.cancel() })
        return await request.answer(to: url).map { (title($0.title), $0.last) }
    }

    /// `text` as the title of a page would be: plain text on one line, and not too long. Nil if nothing is left.
    static func title(_ text: String?) -> String? {
        guard let text, let page = URL(string: "https://example.com/") else { return nil }
        // A page's title goes through the same, so what is a sign of HTML is written as such.
        let html = text.replacing("&", with: "&amp;").replacing("<", with: "&lt;")
        let data = Data("<title>\(html)</title>".utf8)
        // not a text: HTTP
        return PageTags(html: data, contentType: "text/html; charset=utf-8", page: page).title
    }
}

/// One question, which gets one answer.
@MainActor
final class AppleRequest {
    typealias Answer = (title: String?, last: URL?)

    private let start: @MainActor (URL, @escaping @Sendable (Answer?) -> Void) -> Void
    private let stop: @MainActor () -> Void
    private var continuation: CheckedContinuation<Answer?, Never>?
    private var isCancelled = false

    /// `start` asks, and passes on what comes, on any thread. `stop` ends that.
    init(
        start: @escaping @MainActor (URL, @escaping @Sendable (Answer?) -> Void) -> Void,
        stop: @escaping @MainActor () -> Void
    ) {
        self.start = start
        self.stop = stop
    }

    /// The first answer to `url`; nil when the task is cancelled before it comes. Call it once.
    func answer(to url: URL) async -> Answer? {
        await withTaskCancellationHandler {
            await run(url)
        } onCancel: {
            Task { @MainActor in cancel() }
        }
    }

    private func run(_ url: URL) async -> Answer? {
        // From here to the end of the closure nothing else runs on the main actor, so no cancellation is missed.
        guard !isCancelled, !Task.isCancelled else { return nil }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            start(url) { answer in Task { @MainActor in self.finish(answer) } }
        }
    }

    /// Doesn't wait for macOS to say that it ended.
    private func cancel() {
        isCancelled = true
        stop()
        finish(nil)
    }

    private func finish(_ answer: Answer?) {
        continuation?.resume(returning: answer)
        continuation = nil
    }
}
