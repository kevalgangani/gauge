import Foundation
import GaugeTestSupport
import Testing
import os

@testable import ClipboardFeature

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
            let start = [Data("<title>A</title><meta property=og:image content=/a.png><meta name=x".utf8)]
            site["/a"] = Answer(body: start, failure: .timedOut)
            guard case .page(let tags, _) = await site.fetcher.page(site.url("/a")) else {
                return #expect(Bool(false))
            }
            #expect(tags.title == "A" && tags.images == [site.url("/a.png")])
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
}
