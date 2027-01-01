import Foundation
import LinkPresentation
import UniformTypeIdentifiers

/// Asks macOS for the title and picture of a page, for a site that doesn't show them to ``PageFetcher``.
///
/// Gauge has no say over what this opens, so it gets only an address that ``LinkPolicy`` accepted, and never one of a
/// link where the policy refused anything. What can't be promised, as seen on macOS 27.3 with a site on this Mac:
/// - It follows redirects by itself, and loads the picture, the icon and the video a page names, wherever they are.
///   The page's scripts, styles and frames weren't loaded.
/// - Without these there is no picture at all: `shouldFetchSubresources` is for all or none of them.
/// - It sends the person's languages, and a cookie from a redirect goes back to that site within the same fetch.
///   It doesn't name Gauge.
///
/// Only the title and the picture are used; the icon and the video are dropped.
@MainActor
enum AppleFetcher {
    private static let timeLimit: TimeInterval = 15

    /// The title and picture of `url`, which the policy accepted; nil when macOS got nothing, or when the task is
    /// cancelled, which ends the requests too.
    static func fetch(_ url: URL) async -> (title: String?, picture: Data?)? {
        let request = AppleRequest(timeLimit: timeLimit)
        return await withTaskCancellationHandler {
            await request.run(url)
        } onCancel: {
            Task { @MainActor in request.cancel() }
        }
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
private final class AppleRequest {
    typealias Answer = (title: String?, picture: Data?)

    private let provider = LPMetadataProvider()
    private var continuation: CheckedContinuation<Answer?, Never>?
    private var isCancelled = false

    init(timeLimit: TimeInterval) {
        provider.timeout = timeLimit
        provider.shouldFetchSubresources = true
    }

    func run(_ url: URL) async -> Answer? {
        guard !isCancelled, !Task.isCancelled else { return nil }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            provider.startFetchingMetadata(for: url) { @Sendable [self] metadata, _ in
                // This is on a queue of its own.
                guard let metadata else { return Self.pass(nil, to: self) }
                let title = metadata.title
                guard let image = metadata.imageProvider else { return Self.pass((title, nil), to: self) }
                _ = image.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    let picture = data.flatMap { $0.count <= PageFetcher.pictureLimit ? $0 : nil }
                    Self.pass((title, picture), to: self)
                }
            }
        }
    }

    /// Doesn't wait for macOS to say that it ended.
    func cancel() {
        isCancelled = true
        provider.cancel()
        finish(nil)
    }

    nonisolated private static func pass(_ answer: Answer?, to request: AppleRequest) {
        Task { @MainActor in request.finish(answer.map { (AppleFetcher.title($0.title), $0.picture) }) }
    }

    private func finish(_ answer: Answer?) {
        continuation?.resume(returning: answer)
        continuation = nil
    }
}
