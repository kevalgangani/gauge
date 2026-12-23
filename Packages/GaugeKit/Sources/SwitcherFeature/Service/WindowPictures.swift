import CoreGraphics
import Observation

/// The pictures of windows, kept in memory only and taken anew each time the switcher opens.
@MainActor
@Observable
final class WindowPictures {
    /// The most pictures kept. That many cards fill the largest displays; at the sizes the cards
    /// have, they take some tens of megabytes.
    static let limit = 60
    /// A picture normally takes a few hundredths of a second. One that takes this long means that
    /// the Mac is struggling, and is followed by ``rest`` without any.
    static let slow: Duration = .milliseconds(400)
    /// Long enough for whatever it was to pass.
    static let rest: Duration = .seconds(60)

    /// The newest picture of each window.
    private(set) var pictures: [CGWindowID: CGImage] = [:]

    /// The windows whose picture is still to be taken while the switcher is open, next first.
    @ObservationIgnored private var wanted: [CGWindowID] = []
    /// The windows in the order their pictures were last asked for, latest last.
    @ObservationIgnored private var asked: [CGWindowID] = []
    @ObservationIgnored private var longestSide = 0
    @ObservationIgnored private var restsUntil: ContinuousClock.Instant?
    /// Takes them one by one. There is never a second one, however long a picture takes.
    @ObservationIgnored private(set) var work: Task<Void, Never>?
    @ObservationIgnored private let taker: any PictureTaking
    @ObservationIgnored private let now: () -> ContinuousClock.Instant

    init(taker: any PictureTaking = PictureTaker(), now: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.taker = taker
        self.now = now
    }

    /// Takes new pictures of `windows`, the first ones first, with no side longer than
    /// `longestSide` pixels. The earlier ones stay until then.
    func take(_ windows: [CGWindowID], longestSide: Int) {
        self.longestSide = longestSide
        wanted = Array(windows.prefix(Self.limit))
        note(wanted)
        startWorking()
    }

    /// Takes pictures of windows that opened meanwhile, after those still to be taken.
    func add(_ windows: [CGWindowID]) {
        let new = windows.filter { !wanted.contains($0) }
        wanted = Array((wanted + new).prefix(Self.limit))
        note(new)
        startWorking()
    }

    /// Takes the pictures of `windows` before the others, if they are still to be taken.
    func prefer(_ windows: [CGWindowID]) {
        let first = windows.filter(wanted.contains)
        wanted = first + wanted.filter { !first.contains($0) }
    }

    /// Puts a picture there without taking it, for images of the panel made in tests.
    func keep(_ picture: CGImage?, of window: CGWindowID) {
        asked.append(window)
        pictures[window] = picture
    }

    /// Takes no more pictures, and keeps those there are for the next time.
    func stop() {
        wanted = []
    }

    func forget(_ window: CGWindowID) {
        wanted.removeAll { $0 == window }
        asked.removeAll { $0 == window }
        pictures[window] = nil
    }

    /// Forgets all, or all but those of the windows `there`.
    func forgetAll(except there: Set<CGWindowID> = []) {
        wanted.removeAll { !there.contains($0) }
        asked.removeAll { !there.contains($0) }
        if pictures.keys.contains(where: { !there.contains($0) }) {
            pictures = pictures.filter { there.contains($0.key) }
        }
    }

    private func note(_ windows: [CGWindowID]) {
        asked.removeAll(where: windows.contains)
        // The first ones are asked for last here, so they are the last to go.
        asked += windows.reversed()
        for window in asked.prefix(max(asked.count - Self.limit, 0)) { pictures[window] = nil }
        asked = asked.suffix(Self.limit)
    }

    private func startWorking() {
        guard work == nil, !wanted.isEmpty, restsUntil.map({ now() >= $0 }) ?? true else { return }
        work = Task {
            if await taker.isAllowed() { while await takeNext() {} } else { wanted = [] }
            work = nil
        }
    }

    /// Takes the next picture. False when there is none to take.
    private func takeNext() async -> Bool {
        guard !wanted.isEmpty else { return false }
        let window = wanted.removeFirst()
        let start = now()
        let picture = await taker.picture(of: window, longestSide: longestSide)
        // It may have been forgotten meanwhile: the window closed or the switcher was turned off.
        if let picture, asked.contains(window) { pictures[window] = picture }
        guard now() - start < Self.slow else {
            restsUntil = now() + Self.rest
            wanted = []
            return false
        }
        return true
    }
}
