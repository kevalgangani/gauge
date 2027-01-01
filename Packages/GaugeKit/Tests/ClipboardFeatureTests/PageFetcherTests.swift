import Foundation
import Testing

@testable import ClipboardFeature

/// Pins what is asked of a site, and how much of its answer is read. ``StubProtocol`` answers.
@Suite struct PageFetcherTests {
    typealias Answer = StubSite.Answer

    private func withSite(_ body: (StubSite) async throws -> Void) async rethrows {
        let site = StubSite()
        defer { site.close() }
        try await body(site)
    }

    private func title(_ result: PageFetcher.Result) -> String? {
        guard case .page(let tags, _) = result else { return nil }
        return tags.title
    }

    // MARK: Pages

    @Test func itReadsAPage() async throws {
        await withSite { site in
            site["/a"] = .html("<title>A page</title><meta property=og:image content=/a.png></head>")
            let result = await site.fetcher.page(site.url("/a"))
            guard case .page(let tags, let last) = result else { return #expect(Bool(false), "\(result)") }
            #expect(tags.title == "A page" && tags.images == [site.url("/a.png")] && last == site.url("/a"))
            #expect(site.asked == ["/a"])
        }
    }

    /// The policy's address is asked, not the one that was given.
    @Test func itAsksTheAddressThePolicyGives() async throws {
        try await withSite { site in
            site["/a"] = .html("<title>A</title>")
            let given = try #require(URL(string: "http://\(site.host.uppercased()).:443/a#part"))
            #expect(title(await site.fetcher.page(given)) == "A")
            #expect(site.requests.map(\.url) == [site.url("/a")])
        }
    }

    @Test func aRefusedLinkIsNotAsked() async throws {
        await withSite { site in
            #expect(await site.fetcher.page(site.url("/login")) == .policyRefused)
            site.place(site.host, at: ["10.0.0.1"])
            #expect(await site.fetcher.page(site.url("/a")) == .policyRefused)
            site.place(site.host, at: [])
            #expect(await site.fetcher.page(site.url("/a")) == .offline)
            #expect(site.asked.isEmpty)
        }
    }

    // MARK: Redirects

    @Test func itFollowsRedirectsFromTheLastAddress() async throws {
        await withSite { site in
            site["/a/b"] = .redirect("c")
            site["/a/c"] = .redirect("http://www.\(site.host)/d")
            site["www/d"] = .html("<title>D</title><meta property=og:image content=e.png>")
            let result = await site.fetcher.page(site.url("/a/b"))
            guard case .page(let tags, let last) = result else { return #expect(Bool(false), "\(result)") }
            #expect(last.absoluteString == "https://www.\(site.host)/d")
            #expect(tags.images.map(\.absoluteString) == ["https://www.\(site.host)/e.png"])
            #expect(site.asked == ["/a/b", "/a/c", "www/d"])
        }
    }

    @Test(arguments: ["/login", "https://inside.HOST/x", "http://192.168.0.1/", "https://HOST:8443/", "ftp://HOST/"])
    func aRedirectToARefusedAddressStops(_ target: String) async throws {
        await withSite { site in
            site.place("inside." + site.host, at: ["8.8.8.8", "192.168.0.1"])
            site["/a"] = .redirect(target.replacing("HOST", with: site.host))
            #expect(await site.fetcher.page(site.url("/a")) == .policyRefused)
            #expect(site.asked == ["/a"])
        }
    }

    @Test func aRedirectToAnUnknownHostIsAsWithoutANetwork() async throws {
        await withSite { site in
            site.place("gone." + site.host, at: [])
            site["/a"] = .redirect("https://gone.\(site.host)/")
            #expect(await site.fetcher.page(site.url("/a")) == .offline)
            #expect(site.asked == ["/a"])
        }
    }

    @Test func sixRedirectsAreTooMany() async throws {
        await withSite { site in
            for number in 1...6 { site["/\(number)"] = .redirect("/\(number + 1)") }
            site["/7"] = .html("<title>Seven</title>")
            #expect(await title(site.fetcher.page(site.url("/2"))) == "Seven")
            #expect(site.asked.count == 6)
            #expect(await site.fetcher.page(site.url("/1")) == .failed)
            #expect(site.asked.count == 12)
        }
    }

    // MARK: What a site learns

    @Test func itSendsNoCookiesAndNotGaugesName() async throws {
        await withSite { site in
            var first = Answer.redirect("/b")
            first.headers["Set-Cookie"] = "id=1; Path=/"
            site["/a"] = first
            site["/b"] = .html("<title>B</title>")
            site["/c.png"] = .picture(Data([1]))
            _ = await site.fetcher.page(site.url("/a"))
            _ = await site.fetcher.picture(site.url("/c.png"))
            #expect(site.requests.count == 3)
            for request in site.requests {
                let headers = request.allHTTPHeaderFields ?? [:]
                #expect(Set(headers.keys) == ["Accept", "Accept-Encoding", "Accept-Language", "User-Agent"])
                #expect(headers["User-Agent"] == "Mozilla/5.0 (compatible; LinkPreview/1.0)")
                #expect(headers["Accept-Language"] == "en" && headers["Accept-Encoding"] == "gzip")
                #expect(!request.httpShouldHandleCookies && request.httpMethod == "GET")
            }
        }
    }

    @Test func nothingIsKeptOrShared() {
        let configuration = PageFetcher.configuration()
        #expect(configuration.httpCookieStorage == nil && !configuration.httpShouldSetCookies)
        #expect(configuration.urlCache == nil && configuration.urlCredentialStorage == nil)
        #expect(configuration.timeoutIntervalForRequest == 10 && configuration.timeoutIntervalForResource == 10)
        #expect(!configuration.waitsForConnectivity)
    }

    /// What the connection was made to, once it is known. A proxy's address says nothing about the site.
    @Test func aConnectionIntoTheLocalNetworkIsSeen() {
        #expect(PageFetcher.isInside("192.168.0.1", isProxy: false))
        #expect(PageFetcher.isInside("fe80::1%en0", isProxy: false))
        #expect(!PageFetcher.isInside("8.8.8.8", isProxy: false) && !PageFetcher.isInside(nil, isProxy: false))
        #expect(!PageFetcher.isInside("127.0.0.1", isProxy: true))
    }

    // MARK: How much is read

    @Test func itStopsAtTheEndOfTheHeadOrAMegabyte() async throws {
        await withSite { site in
            let filler = Data(repeating: 0x20, count: 50_000)
            // The end comes in two pieces, and another tag begins like it.
            let start = ["<title>A</title></header>", "</HE", "AD ><title>B</title>"].map { Data($0.utf8) }
            site["/head"] = Answer(body: start + Array(repeating: filler, count: 60))
            #expect(await title(site.fetcher.page(site.url("/head"))) == "A")
            let afterHead = site.sent
            #expect(afterHead < 1_000_000)
            site["/endless"] = Answer(body: [Data("<title>C</title>".utf8)] + Array(repeating: filler, count: 100))
            #expect(await title(site.fetcher.page(site.url("/endless"))) == "C")
            #expect(site.sent - afterHead < 3_000_000)
        }
    }

    @Test(arguments: ["application/pdf", "image/png", "text/plain", "application/json"])
    func onlyHTMLIsRead(_ type: String) async throws {
        await withSite { site in
            site["/a"] = Answer(
                headers: ["Content-Type": type], body: [Data("<title>A</title>".utf8)])
            #expect(await site.fetcher.page(site.url("/a")) == .failed)
            site["/b"] = Answer(
                headers: ["Content-Type": "Application/XHTML+xml"], body: [Data("<title>B</title>".utf8)])
            #expect(await title(site.fetcher.page(site.url("/b"))) == "B")
        }
    }

    /// Only gzip was asked for. Others can grow a thousand times more at once.
    @Test(arguments: ["br", "gzip, gzip", "zstd"]) func anotherCompressionIsNotRead(_ name: String) async throws {
        await withSite { site in
            site["/a"] = Answer(
                headers: ["Content-Type": "text/html", "Content-Encoding": name], body: [Data("<title>A".utf8)])
            #expect(await site.fetcher.page(site.url("/a")) == .failed)
        }
    }

    @Test func anEmptyAnswerIsAFailure() async throws {
        await withSite { site in
            site["/a"] = Answer()
            #expect(await site.fetcher.page(site.url("/a")) == .failed)
        }
    }

    // MARK: Failures

    @Test(arguments: [401, 403, 429]) func aSiteThatRefuses(_ status: Int) async throws {
        await withSite { site in
            site["/a"] = .redirect("/b")
            site["/b"] = .status(status)
            #expect(await site.fetcher.page(site.url("/a")) == .siteRefused(last: site.url("/b")))
        }
    }

    @Test(arguments: [204, 304, 404, 410, 500, 503]) func otherAnswersAreFailures(_ status: Int) async throws {
        await withSite { site in
            site["/a"] = .status(status)
            #expect(await site.fetcher.page(site.url("/a")) == .failed)
        }
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, PageFetcher.Result.offline), (.cannotFindHost, .offline),
        (.networkConnectionLost, .offline), (.timedOut, .failed), (.cannotConnectToHost, .failed),
        (.serverCertificateUntrusted, .failed),
    ])
    func itTellsAMissingNetworkFromOtherFailures(_ code: URLError.Code, _ expected: PageFetcher.Result) async {
        await withSite { site in
            site["/a"] = .failure(code)
            #expect(await site.fetcher.page(site.url("/a")) == expected)
            let picture = await site.fetcher.picture(site.url("/a"))
            #expect(picture == (expected == .offline ? .offline : .failed))
        }
    }

    @Test(.timeLimit(.minutes(1))) func aCancelledRequestEndsAtOnce() async throws {
        await withSite { site in
            site["/a"] = .hanging
            let task = Task { await site.fetcher.page(site.url("/a")) }
            while site.asked.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
            task.cancel()
            #expect(await task.value == .failed)
        }
    }

    // MARK: Pictures

    @Test func aPictureGoesThroughThePolicy() async throws {
        await withSite { site in
            let fetcher = site.fetcher
            site["/signature/a.png"] = .picture(Data([1, 2]))
            #expect(await fetcher.picture(site.url("/signature/a.png?token=1")) == .data(Data([1, 2])))
            site["/b.png"] = .redirect("https://inside.\(site.host)/b.png")
            site.place("inside." + site.host, at: ["127.0.0.1"])
            #expect(await fetcher.picture(site.url("/b.png")) == .policyRefused)
            site.place("gone." + site.host, at: [])
            let gone = URL(string: "https://gone.\(site.host)/") ?? site.url()
            #expect(await fetcher.picture(gone) == .offline)
            #expect(site.asked == ["/signature/a.png", "/b.png"])
        }
    }

    @Test func aPictureThatIsTooLargeIsGivenUp() async throws {
        await withSite { site in
            let fetcher = site.fetcher
            site["/a.png"] = Answer(
                headers: ["Content-Type": "image/png"], body: Array(repeating: Data(count: 100), count: 100))
            #expect(await fetcher.picture(site.url("/a.png"), limit: 10_000) == .data(Data(count: 10_000)))
            #expect(await fetcher.picture(site.url("/a.png"), limit: 9_999) == .failed)
            let before = site.sent
            site["/told.png"] = Answer(
                headers: ["Content-Type": "image/png", "Content-Length": "20000000"],
                body: Array(repeating: Data(count: 100_000), count: 200))
            #expect(await fetcher.picture(site.url("/told.png")) == .failed)
            #expect(site.sent - before < 5_000_000)
        }
    }

    @Test(arguments: ["text/html", "image/svg+xml", "application/pdf"])
    func whatIsNoPictureIsNotRead(_ type: String) async throws {
        await withSite { site in
            site["/a"] = Answer(headers: ["Content-Type": type], body: [Data([1])])
            #expect(await site.fetcher.picture(site.url("/a")) == .failed)
        }
    }
}
