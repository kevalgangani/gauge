import Foundation
import os

/// Asks a site for a page and its pictures, and learns and tells as little as it can on the way.
///
/// Each address goes through ``LinkPolicy`` first: the link's, every redirect's and every picture's. Only the address
/// that the policy gives is asked. A site gets no cookies, no name and password, and nothing that names Gauge or the
/// person; nothing of a request is kept for the next.
///
/// A name can lead elsewhere between the policy's look and the request. So where the connection went is checked too,
/// before anything of the answer is used. What that leaves:
/// - The request itself has been sent by then. As it is always https, only to a computer with a valid certificate for
///   that name, which a router or a printer hasn't.
/// - With a proxy, iCloud Private Relay among them, only the proxy's address is known.
struct PageFetcher: Sendable {
    /// What came of a link.
    enum Result: Equatable, Sendable {
        /// What the page says, and its address after all redirects.
        case page(PageTags, last: URL)
        /// The site answers, but not to this kind of visitor.
        case siteRefused(last: URL)
        /// The link, or where it was redirected to, mustn't be asked.
        case policyRefused
        /// There is no network, or nobody knows the host.
        case offline
        case failed
    }

    /// What came of a picture.
    enum Picture: Equatable, Sendable {
        /// What the site sent. Whether it is a picture is for ``PreviewPictures`` to say.
        case data(Data)
        /// It, or where it was redirected to, mustn't be asked.
        case policyRefused
        /// There is no network, or nobody knows the host.
        case offline
        case failed
    }

    /// The most bytes of a page's picture.
    static let pictureLimit = 10_000_000
    /// The most bytes of a site's icon.
    static let iconLimit = 1_000_000
    private static let mostRedirects = 5
    /// How long one request may take, in seconds.
    private static let timeLimit: TimeInterval = 10

    private let policy: LinkPolicy
    private let protocolClasses: [AnyClass]

    /// `protocolClasses` answer in place of the network, for tests.
    init(policy: LinkPolicy, protocolClasses: [AnyClass] = []) {
        self.policy = policy
        self.protocolClasses = protocolClasses
    }

    /// Reads what the page at `url` says about itself.
    func page(_ url: URL) async -> Result {
        switch await load(url, .page, check: policy.allowed) {
        case .body(let data, let type, let last):
            .page(PageTags(html: data, contentType: type, page: last), last: last)
        case .siteRefused(let last): .siteRefused(last: last)
        case .policyRefused: .policyRefused
        case .offline: .offline
        case .failed: .failed
        }
    }

    /// Loads the picture at `url`, of at most `limit` bytes.
    func picture(_ url: URL, limit: Int = pictureLimit) async -> Picture {
        switch await load(url, .picture(limit: limit), check: policy.allowedPicture) {
        case .body(let data, _, _): .data(data)
        case .policyRefused: .policyRefused
        case .offline: .offline
        case .siteRefused, .failed: .failed
        }
    }

    // MARK: Asking

    private enum Loaded {
        case body(Data, type: String?, last: URL)
        case siteRefused(last: URL)
        case policyRefused, offline, failed
    }

    /// Follows `url` to its end. Each redirect is a request of its own, so that it starts with nothing from the one
    /// before, and only after it is known where that one went.
    private func load(
        _ url: URL, _ wanted: PageRequest.Wanted, check: (URL) async -> LinkPolicy.Answer
    ) async -> Loaded {
        let session = URLSession(configuration: Self.configuration(protocolClasses))
        defer { session.finishTasksAndInvalidate() }
        var next = url
        for _ in 0...Self.mostRedirects {
            let answer = await check(next)
            // A lookup that is cancelled finds nothing, which says nothing about the network.
            if Task.isCancelled { return .failed }
            guard case .allowed(let address) = answer else { return answer == .refused ? .policyRefused : .offline }
            let end = await PageRequest(wanted).run(address, in: session)
            if Task.isCancelled { return .failed }
            switch end {
            case .redirect(let target): next = target
            case .body(let data, let type): return .body(data, type: type, last: address)
            case .siteRefused: return .siteRefused(last: address)
            case .wentInside: return .policyRefused
            case .offline: return .offline
            case .failed: return .failed
            }
        }
        return .failed
    }

    /// A session that remembers nothing.
    static func configuration(_ protocolClasses: [AnyClass] = []) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = timeLimit
        configuration.timeoutIntervalForResource = timeLimit
        configuration.waitsForConnectivity = false
        if !protocolClasses.isEmpty { configuration.protocolClasses = protocolClasses }
        return configuration
    }

    /// Whether a connection to `address` went to this Mac or into the local network.
    static func isInside(_ address: String?, isProxy: Bool) -> Bool {
        guard let address, !isProxy else { return false }
        return LinkPolicy.isPrivate(address)
    }
}

/// One request, without its redirects. It reads the answer as it comes and stops when it has enough.
private final class PageRequest: NSObject, Sendable {
    /// What is asked for, and how much of it is read.
    struct Wanted: Sendable {
        var accept: String
        var limit: Int
        /// Whether only the head of a page is read, and what is beyond the limit is left out. Otherwise an answer
        /// beyond the limit is of no use.
        var isPage: Bool

        static let page = Wanted(accept: "text/html,application/xhtml+xml", limit: 1 << 20, isPage: true)
        static func picture(limit: Int) -> Wanted { Wanted(accept: "image/*", limit: limit, isPage: false) }

        func takes(_ type: String?) -> Bool {
            guard let type = type?.lowercased() else { return false }
            if isPage { return ["text/html", "application/xhtml+xml"].contains(type) }
            // Some sites don't say what it is. Drawings such as SVG can have much more in them than a picture.
            return type.hasPrefix("image/") && !type.hasPrefix("image/svg") || type == "application/octet-stream"
        }
    }

    enum End: Sendable {
        case body(Data, type: String?)
        case redirect(URL)
        case siteRefused
        /// The connection was made to an address that the policy refuses.
        case wentInside
        case offline, failed
    }

    private struct State {
        var body = Data()
        var type: String?
        /// Set as soon as nothing more is read.
        var end: End?
        var wentInside = false
        var continuation: CheckedContinuation<End, Never>?
    }

    /// All that is sent besides the address and what is wanted. It is the same on every Mac.
    private static let headers = [
        "User-Agent": "Mozilla/5.0 (compatible; LinkPreview/1.0)",  // not a text: HTTP
        // Otherwise these would be the person's languages.
        "Accept-Language": "en",  // not a text: HTTP
        "Accept-Encoding": "gzip",  // not a text: HTTP
    ]

    private let wanted: Wanted
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(_ wanted: Wanted) { self.wanted = wanted }

    func run(_ url: URL, in session: URLSession) async -> End {
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.allHTTPHeaderFields = Self.headers
        request.setValue(wanted.accept, forHTTPHeaderField: "Accept")  // not a text: HTTP
        let task = session.dataTask(with: request)
        task.delegate = self
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                state.withLock { $0.continuation = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    /// Ends it with what the headers say, or nil if its body is to be read.
    private func end(for response: URLResponse) -> End? {
        guard let response = response as? HTTPURLResponse else { return .failed }
        if [401, 403, 429].contains(response.statusCode) { return .siteRefused }
        // What is compressed comes in large pieces: with gzip up to a thousand times what was sent, and with others
        // far more. So no other is taken, whatever the site likes to send.
        let compression = response.value(forHTTPHeaderField: "content-encoding")?.lowercased() ?? "identity"
        guard (200..<300).contains(response.statusCode), wanted.takes(response.mimeType),
            ["identity", "gzip"].contains(compression),
            wanted.isPage || response.expectedContentLength <= Int64(wanted.limit)
        else { return .failed }
        return nil
    }

    /// Whether `data` has the end tag of a head after `start`.
    private static func hasHeadEnd(_ data: Data, from start: Int) -> Bool {
        let tag = Array("</head".utf8)
        return data.withUnsafeBytes { bytes in
            guard bytes.count > tag.count else { return false }
            return (start..<max(start, bytes.count - tag.count)).contains { index in
                // `</header>` is another one.
                bytes[index] == tag[0] && !LinkPolicy.isLetterOrDigit(bytes[index + tag.count])
                    && tag.indices.dropFirst().allSatisfy { bytes[index + $0] | 0x20 == tag[$0] | 0x20 }
            }
        }
    }

    private static func end(for error: any Error) -> End {
        let offline: Set<URLError.Code> = [
            .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed, .dataNotAllowed,
            .internationalRoamingOff, .callIsActive,
        ]
        return (error as? URLError).map { offline.contains($0.code) } == true ? .offline : .failed
    }
}

extension PageRequest: URLSessionDataDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        state.withLock { state in
            if state.end == nil { state.end = request.url.map { .redirect($0) } ?? .failed }
        }
        completionHandler(nil)
        task.cancel()
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // macOS judges a site's certificate. Anything else asks who the person is.
        let isServer = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(isServer ? .performDefaultHandling : .rejectProtectionSpace, nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let isRead = state.withLock { state in
            if state.end == nil { state.end = end(for: response) }
            state.type = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "content-type")
            return state.end == nil
        }
        completionHandler(isRead ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let isEnough = state.withLock { state in
            guard state.end == nil else { return true }
            let known = state.body.count
            state.body.append(data.prefix(wanted.limit - known))
            if wanted.isPage {
                // The tag can have begun in the piece before.
                if state.body.count == wanted.limit || Self.hasHeadEnd(state.body, from: max(0, known - 6)) {
                    state.end = .body(state.body, type: state.type)
                }
            } else if known + data.count > wanted.limit {
                state.end = .failed
            }
            return state.end != nil
        }
        if isEnough { dataTask.cancel() }
    }

    /// Comes before the next one, also when the task was cancelled.
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let wentInside = metrics.transactionMetrics.contains {
            PageFetcher.isInside($0.remoteAddress, isProxy: $0.isProxyConnection)
        }
        state.withLock { $0.wentInside = wentInside }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (end, continuation) = state.withLock { state in
            let whole = state.body.isEmpty ? End.failed : .body(state.body, type: state.type)
            let end = state.end ?? error.map(Self.end(for:)) ?? whole
            defer { state = State() }
            return (state.wentInside ? .wentInside : end, state.continuation)
        }
        continuation?.resume(returning: end)
    }
}
