import CoreGraphics
import Foundation

/// Takes a picture of one window. ``PictureTaker`` is the real one; tests use a fake.
protocol PictureTaking: Sendable {
    /// Whether pictures may be taken at all now.
    func isAllowed() async -> Bool
    /// Takes a picture of `window`, no side longer than `longestSide` pixels.
    func picture(of window: CGWindowID, longestSide: Int) async -> TakenPicture
}

struct TakenPicture: Sendable {
    /// Nil when there is none.
    let image: CGImage?
    /// How long macOS took, without any wait for one of Gauge's threads.
    let time: Duration
}

/// Takes pictures one after another on a thread of its own, which is the only one that ever waits
/// for them.
struct PictureTaker: PictureTaking {
    private let queue = DispatchQueue(label: "io.github.gauge.switcher.pictures", qos: .userInitiated)

    private func onQueue<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async -> Result {
        await withCheckedContinuation { continuation in queue.async { continuation.resume(returning: work()) } }
    }

    func isAllowed() async -> Bool {
        await onQueue { CGPreflightScreenCaptureAccess() }
    }

    func picture(of window: CGWindowID, longestSide: Int) async -> TakenPicture {
        await onQueue {
            let start = ContinuousClock.now
            // Asked each time, since the screen can be locked at any moment.
            let isAllowed = Self.isUserAtScreen(CGSessionCopyCurrentDictionary() as? [String: Any])
            let picture = isAllowed ? WindowServer.picture(of: window) : nil
            let time = ContinuousClock.now - start
            return TakenPicture(image: picture.map { Self.scaled($0, longestSide: longestSide) }, time: time)
        }
    }

    /// Whether this user has the screen and it isn't locked, by macOS's description of the session.
    static func isUserAtScreen(_ session: [String: Any]?) -> Bool {
        guard let session else { return false }
        // The second key isn't documented; it is only there while the screen is locked.
        return session[kCGSessionOnConsoleKey] as? Bool == true && session["CGSSessionScreenIsLocked"] as? Bool != true
    }

    /// `picture` made smaller until no side is longer than `longestSide`. A large window takes 30 MB
    /// in full, and a card shows a small part of that.
    static func scaled(_ picture: CGImage, longestSide: Int) -> CGImage {
        let longest = max(picture.width, picture.height)
        guard longest > longestSide, longestSide > 0 else { return picture }
        let factor = Double(longestSide) / Double(longest)
        let width = max(Int(Double(picture.width) * factor), 1)
        let height = max(Int(Double(picture.height) * factor), 1)
        let layout = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let space = picture.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: layout)
        else { return picture }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? picture
    }
}
