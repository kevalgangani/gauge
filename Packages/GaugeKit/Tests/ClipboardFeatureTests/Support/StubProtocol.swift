import Foundation
import os

@testable import ClipboardFeature

/// Answers requests in place of the network. Each test has a ``StubSite`` with a name of its own, so they can run
/// side by side. A request to any other host fails the way it does without a network.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    fileprivate static let sites = OSAllocatedUnfairLock<[String: StubSite]>(initialState: [:])

    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host() ?? ""
        let site = Self.sites.withLock { sites in sites.first { host == $0.key || host.hasSuffix("." + $0.key) }?.value
        }
        guard let site, let url = request.url else { return fail(.notConnectedToInternet) }
        let answer = site.answer(to: request)
        if let failure = answer.failure, answer.body.isEmpty { return fail(failure) }
        guard !answer.hangs || !answer.body.isEmpty,
            let response = HTTPURLResponse(
                url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)
        else { return }
        if let target = answer.headers["Location"].flatMap({ URL(string: $0, relativeTo: url) }) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
        send(answer.body[...], of: answer, to: site)
    }

    /// One piece after the other, as from a network, until the session has enough.
    private func send(_ pieces: ArraySlice<Data>, of answer: StubSite.Answer, to site: StubSite) {
        guard !isStopped.withLock({ $0 }) else { return }
        guard let piece = pieces.first else {
            if let failure = answer.failure {
                // A session drops what it hasn't passed on by then, and a real failure takes its time.
                let end = Timer(timeInterval: 0.1, repeats: false) { _ in self.fail(failure) }
                return RunLoop.current.add(end, forMode: .common)
            }
            if !answer.hangs { client?.urlProtocolDidFinishLoading(self) }
            return
        }
        site.count(piece.count)
        client?.urlProtocol(self, didLoad: piece)
        // The client is only to be called from here, and needs a moment to say that it has enough.
        let next = Timer(timeInterval: 0.002, repeats: false) { _ in self.send(pieces.dropFirst(), of: answer, to: site)
        }
        RunLoop.current.add(next, forMode: .common)
    }

    private func fail(_ code: URLError.Code) { client?.urlProtocol(self, didFailWithError: URLError(code)) }

    override func stopLoading() { isStopped.withLock { $0 = true } }
}

/// A made-up site with its pages.
final class StubSite: Sendable {
    struct Answer: Sendable {
        var status = 200
        var headers = ["Content-Type": "text/html; charset=utf-8"]
        var body: [Data] = []
        /// What goes wrong after the body, or at once without one.
        var failure: URLError.Code?
        /// Whether it never ends; without a body it doesn't even answer.
        var hangs = false

        static func html(_ text: String) -> Answer { Answer(body: [Data(text.utf8)]) }
        static func status(_ status: Int) -> Answer { Answer(status: status) }
        static func redirect(_ target: String) -> Answer { Answer(status: 302, headers: ["Location": target]) }
        static func picture(_ data: Data) -> Answer { Answer(headers: ["Content-Type": "image/png"], body: [data]) }
        static func failure(_ code: URLError.Code) -> Answer { Answer(failure: code) }
        static let hanging = Answer(hangs: true)
    }

    private struct State {
        var answers: [String: Answer] = [:]
        var requests: [URLRequest] = []
        var sent = 0
        var addresses: [String: [String]] = [:]
        var lookups: [String] = []
    }

    private static let number = OSAllocatedUnfairLock(initialState: 0)
    /// Its name.
    let host: String
    private let state = OSAllocatedUnfairLock(initialState: State())

    init() {
        let number = Self.number.withLock { number in
            number += 1
            return number
        }
        host = "site\(number).example.com"
        StubProtocol.sites.withLock { $0[host] = self }
    }

    /// Takes the site away.
    func close() { _ = StubProtocol.sites.withLock { $0.removeValue(forKey: host) } }

    /// Each answer by its path, or by `host/path` for a part of the site such as `cdn.` and its name.
    subscript(path: String) -> Answer? {
        get { state.withLock { $0.answers[path] } }
        set { state.withLock { $0.answers[path] = newValue } }
    }

    func url(_ path: String = "/") -> URL { URL(string: "https://\(host)\(path)") ?? URL(filePath: "/") }

    /// What was asked for, as paths; with the host in front when it is a part of the site.
    var asked: [String] { state.withLock { $0.requests.map { key(of: $0) } } }
    var requests: [URLRequest] { state.withLock { $0.requests } }
    /// How many bytes it sent.
    var sent: Int { state.withLock { $0.sent } }
    /// The hosts that were looked up.
    var lookups: [String] { state.withLock { $0.lookups } }

    /// Says where `host` is; none for a name that nobody knows. All others are on the internet.
    func place(_ host: String, at addresses: [String]) { state.withLock { $0.addresses[host] = addresses } }

    /// A policy that looks names up here.
    var policy: LinkPolicy { LinkPolicy { self.addresses(of: $0) } }

    func addresses(of host: String) -> [String] {
        state.withLock { state in
            state.lookups.append(host)
            return state.addresses[host] ?? ["8.8.8.8"]
        }
    }

    var fetcher: PageFetcher { PageFetcher(policy: policy, protocolClasses: [StubProtocol.self]) }

    /// One whose connections were all made to `connection`.
    func fetcher(connectedTo connection: PageFetcher.Connection) -> PageFetcher {
        PageFetcher(policy: policy, protocolClasses: [StubProtocol.self], connections: { _ in [connection] })
    }

    private func key(of request: URLRequest) -> String {
        let path = request.url?.path() ?? ""
        let asked = request.url?.host() ?? ""
        return asked == host ? path : asked.replacing("." + host, with: "") + path
    }

    fileprivate func answer(to request: URLRequest) -> Answer {
        state.withLock { state in
            state.requests.append(request)
            return state.answers[key(of: request)] ?? .status(404)
        }
    }

    fileprivate func count(_ bytes: Int) { state.withLock { $0.sent += bytes } }
}
