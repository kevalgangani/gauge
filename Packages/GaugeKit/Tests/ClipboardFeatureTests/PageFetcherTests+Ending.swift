import Foundation
import GaugeTestSupport
import Testing
import os

@testable import ClipboardFeature

/// A page that breaks off after a title of one letter.
struct BrokenPage: Sendable {
    var type = "text/html"
    var start = ""
    var letter: [UInt8]
    var title: String? = "\u{e9}"
}

/// How requests fail, and that each of them ends.
extension PageFetcherTests {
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

    /// A request can end before anybody waits for that.
    @Test func anEarlyEndIsNotLost() async throws {
        await withSite { site in
            site["/a"] = .hanging
            let session = URLSession(configuration: PageFetcher.configuration([StubProtocol.self]))
            defer { session.invalidateAndCancel() }
            let request = PageRequest(.page)
            let task = session.dataTask(with: site.url("/a"))
            request.urlSession(session, task: task, didCompleteWithError: URLError(.cancelled))
            let hasEnded = OSAllocatedUnfairLock(initialState: false)
            Task {
                _ = await request.run(site.url("/a"), in: session)
                hasEnded.withLock { $0 = true }
            }
            #expect(await waitUntil { hasEnded.withLock { $0 } })
        }
    }

    @Test func requestsOfCancelledTasksAllEnd() async throws {
        await withSite { site in
            site["/a"] = .hanging
            let session = URLSession(configuration: PageFetcher.configuration([StubProtocol.self]))
            defer { session.invalidateAndCancel() }
            let ended = OSAllocatedUnfairLock(initialState: 0)
            for _ in 0..<5_000 {
                Task {
                    withUnsafeCurrentTask { $0?.cancel() }
                    _ = await PageRequest(.page).run(site.url("/a"), in: session)
                    ended.withLock { $0 += 1 }
                }
            }
            #expect(await waitUntil(timeout: .seconds(60)) { ended.withLock { $0 } == 5_000 })
        }
    }

    /// What was read until then counts if it says something, but only when the time was over.
    @Test func aSlowPageGivesWhatItHas() async throws {
        await withSite { site in
            let start = [Data("<title>A</title><meta property=og:image content=https://a.com/a.png><meta name=x".utf8)]
            site["/a"] = Answer(body: start, failure: .timedOut)
            guard case .page(let tags, _) = await site.fetcher.page(site.url("/a")) else {
                return #expect(Bool(false))
            }
            #expect(tags.title == "A" && tags.images.map(\.absoluteString) == ["https://a.com/a.png"])
            site["/b"] = Answer(body: [Data("<title>Not yet all of".utf8)], failure: .timedOut)
            #expect(await site.fetcher.page(site.url("/b")) == .failed)
            site["/c"] = Answer(body: start, failure: .networkConnectionLost)
            #expect(await site.fetcher.page(site.url("/c")) == .offline)
            site["/d.png"] = Answer(headers: ["Content-Type": "image/png"], body: [Data([1])], failure: .timedOut)
            #expect(await site.fetcher.picture(site.url("/d.png")) == .failed)
            site["/e"] = Answer(body: start, hangs: true)
            let task = Task { await site.fetcher.page(site.url("/e")) }
            #expect(await waitUntil { site.sent > 3 * start[0].count })
            task.cancel()
            #expect(await task.value == .failed)
        }
    }

    /// What is after the break could change what is before it: how its letters are to be read, and where its
    /// addresses begin.
    @Test(arguments: [
        BrokenPage(letter: [0xE9], title: nil), BrokenPage(letter: [0xC3, 0xA9]),
        BrokenPage(type: "text/html; charset=windows-1252", letter: [0xE9]),
        BrokenPage(start: "<meta charset=windows-1252>", letter: [0xE9]),
    ])
    func aBrokenPageGivesOnlyWhatIsSure(_ page: BrokenPage) async throws {
        await withSite { site in
            let rest =
                "</title><meta property=og:image content=/a.png><meta property=og:image content=//b.com/b.png>"
                + "<meta property=og:image content=HTTPS://c.com/c.png><link rel=icon href=i.png>"
            let body = [Data((page.start + "<title>").utf8) + Data(page.letter) + Data(rest.utf8)]
            var answer = Answer(headers: ["Content-Type": page.type], body: body, failure: .timedOut)
            site["/a"] = answer
            guard case .page(let tags, _) = await site.fetcher.page(site.url("/a")) else {
                return #expect(Bool(false))
            }
            #expect(tags.title == page.title && !tags.isWhole)
            #expect(tags.images.map { $0.absoluteString.lowercased() } == ["https://c.com/c.png"])
            #expect(tags.icons == [site.url("/favicon.ico")])
            answer.failure = nil
            site["/a"] = answer
            guard case .page(let whole, _) = await site.fetcher.page(site.url("/a")) else {
                return #expect(Bool(false))
            }
            #expect(whole.title == "\u{e9}" && whole.isWhole && whole.images.count == 3)
        }
    }
}
