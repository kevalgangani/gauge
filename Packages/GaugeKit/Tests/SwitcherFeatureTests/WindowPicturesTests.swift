import CoreGraphics
import Testing

@testable import SwitcherFeature

/// Gives a picture only when the test lets it.
@MainActor
private final class FakeTaker: PictureTaking {
    var allowed = true
    var asked: [CGWindowID] = []
    var clock = ContinuousClock.now
    /// How long each picture takes on the fake clock.
    var duration: Duration = .milliseconds(30)
    /// Called while a picture is being taken.
    var during: (CGWindowID) -> Void = { _ in }

    func isAllowed() async -> Bool { allowed }
    func picture(of window: CGWindowID, longestSide: Int) async -> TakenPicture {
        asked.append(window)
        await Task.yield()
        clock += duration
        during(window)
        return TakenPicture(image: image(longestSide, 10), time: duration)
    }
}

private func image(_ width: Int, _ height: Int) -> CGImage? {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
}

@MainActor
struct WindowPicturesTests {
    private let taker = FakeTaker()
    private let pictures: WindowPictures

    init() {
        pictures = WindowPictures(taker: taker) { [taker] in taker.clock }
    }

    @Test func theFirstCardsComeFirst() async {
        pictures.take([3, 1, 2], longestSide: 200)
        await pictures.work?.value
        #expect(taker.asked == [3, 1, 2] && Set(pictures.pictures.keys) == [1, 2, 3])
        #expect(pictures.pictures[1]?.width == 200)
    }

    @Test func thoseNeededSoonerAndNewOnesFindTheirPlace() async {
        taker.during = { [pictures] window in
            if window == 1 {
                pictures.prefer([4, 9])
                pictures.add([5, 4])
            }
        }
        pictures.take([1, 2, 3, 4], longestSide: 200)
        await pictures.work?.value
        #expect(taker.asked == [1, 4, 2, 3, 5])
    }

    @Test func noneAreTakenOnceClosedButEarlierOnesStay() async {
        taker.during = { [pictures] window in if window == 2 { pictures.stop() } }
        pictures.take([1, 2, 3], longestSide: 200)
        await pictures.work?.value
        #expect(taker.asked == [1, 2] && Set(pictures.pictures.keys) == [1, 2])
    }

    /// The fake clock stands still between two looks at it; the real one doesn't.
    @Test func itWorksWithTheRealClockToo() async {
        let pictures = WindowPictures(taker: taker)
        pictures.take([1], longestSide: 200)
        await pictures.work?.value
        #expect(pictures.pictures.count == 1)
    }

    @Test func noneAreTakenWithoutPermission() async {
        taker.allowed = false
        pictures.take([1], longestSide: 200)
        await pictures.work?.value
        #expect(taker.asked.isEmpty && pictures.pictures.isEmpty)
    }

    @Test func aStrugglingMacIsLeftAloneForAWhile() async {
        taker.duration = .seconds(2)
        pictures.take([1, 2], longestSide: 200)
        await pictures.work?.value
        #expect(taker.asked == [1])
        taker.duration = .milliseconds(30)
        pictures.take([1, 2], longestSide: 200)
        await pictures.work?.value
        #expect(taker.asked == [1])
        taker.clock += WindowPictures.rest
        pictures.take([1, 2], longestSide: 200)
        await pictures.work?.value
        #expect(taker.asked == [1, 1, 2])
    }

    @Test func closedWindowsAndTurningOffDropThem() async {
        taker.during = { [pictures] window in if window == 2 { pictures.forget(2) } }
        pictures.take([1, 2, 3], longestSide: 200)
        await pictures.work?.value
        #expect(Set(pictures.pictures.keys) == [1, 3])
        pictures.forgetAll()
        #expect(pictures.pictures.isEmpty)
    }

    @Test func onlySoManyAreKept() async {
        let limit = CGWindowID(WindowPictures.limit)
        pictures.take(Array(1...limit + 20), longestSide: 200)
        await pictures.work?.value
        #expect(pictures.pictures.count == Int(limit) && pictures.pictures[limit + 1] == nil)
        pictures.take([500, 501], longestSide: 200)
        await pictures.work?.value
        // The last cards of last time went.
        #expect(pictures.pictures.count == Int(limit))
        #expect(pictures.pictures[limit] == nil && pictures.pictures[1] != nil && pictures.pictures[500] != nil)
    }

    @Test func picturesAreMadeSmallerButNeverLarger() throws {
        let large = PictureTaker.scaled(try #require(image(3000, 1500)), longestSide: 600)
        #expect(large.width == 600 && large.height == 300)
        let tall = PictureTaker.scaled(try #require(image(10, 3000)), longestSide: 100)
        #expect(tall.width == 1 && tall.height == 100)
        #expect(PictureTaker.scaled(try #require(image(300, 200)), longestSide: 600).width == 300)
    }

    @Test func picturesNeedTheUserAtAnUnlockedScreen() {
        let onConsole = kCGSessionOnConsoleKey as String
        #expect(PictureTaker.isUserAtScreen([onConsole: true]))
        #expect(!PictureTaker.isUserAtScreen([onConsole: true, "CGSSessionScreenIsLocked": true]))
        #expect(!PictureTaker.isUserAtScreen([onConsole: false]))
        #expect(!PictureTaker.isUserAtScreen(nil))
    }
}
