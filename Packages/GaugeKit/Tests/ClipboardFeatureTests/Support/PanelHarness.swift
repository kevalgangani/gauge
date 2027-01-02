import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// The panel's model with a made-up Mac and a store in a temporary folder. No window is there.
@MainActor
struct PanelHarness {
    /// The app the panel is opened from.
    static let app: pid_t = 501

    /// What the model asked others to do.
    final class Requests {
        var opened: [URL] = []
        var shownInFinder: [URL] = []
        var queued: [[Clip]] = []
        var refreshed: [Int64] = []
        /// What comes of each.
        var outcome: PreviewLoader.Outcome?
        var quickLooks: [Clip] = []
        /// But for those that something is being looked for.
        var notices: [ClipboardNotice] = []
        /// The one of those that shows, and how often one was shown.
        var lasting: ClipboardNotice?
        var saysItLooks: Bool { lasting != nil }
        var searches = 0
    }

    let mac = MadeUpMac()
    let settings = ClipboardSettings(defaults: TestDefaults().defaults)
    let store: StoreHarness
    let recorder: Recorder
    let model: PanelModel
    let requests = Requests()

    /// Runs `body` with a panel that is closed, and a recorder that is off.
    static func run(
        helper: PictureHelper = PictureHelper(program: nil), _ body: @MainActor (PanelHarness) async throws -> Void
    ) async throws {
        try await StoreHarness.run { @MainActor store in
            let harness = PanelHarness(store, helper)
            try await body(harness)
            harness.store.letGo()
            harness.model.didClose()
            await harness.recorder.flush()
            await harness.recorder.cleaning?.value
        }
    }

    private init(_ store: StoreHarness, _ helper: PictureHelper) {
        self.store = store
        mac.front = Self.app
        recorder = Recorder(
            mac: mac.mac, settings: settings, store: store.store, helper: helper)
        let paster = Paster(mac: mac.mac, settings: settings) { [requests] notice in
            requests.lasting = notice.duration == nil ? notice : nil
            if requests.saysItLooks { requests.searches += 1 } else { requests.notices.append(notice) }
        } hide: { [requests] in
            requests.lasting = nil
        }
        paster.recorder = recorder
        model = PanelModel(
            store: store.store, recorder: recorder, paster: paster, settings: settings,
            openURL: { [requests] in requests.opened.append($0) })
        model.closePanel = { [mac] in
            mac.log.append("close")
            mac.hasKeyWindow = false
        }
        model.addToQueue = { [requests] in requests.queued.append($0) }
        model.refresh = { [requests] in
            requests.refreshed.append($0)
            return requests.outcome
        }
        model.showInFinder = { [requests] in requests.shownInFinder += $0 }
        model.quickLook = { [requests, weak model] in
            // As ``QuickLook`` does when it opens.
            model?.interrupt()
            requests.quickLooks.append($0)
        }
    }

    /// Opens the panel, which then has the keyboard.
    func open() async {
        mac.hasKeyWindow = true
        await model.willOpen(from: Self.app)
    }

    /// Saves each of `texts`, so the last is the first in the list, and opens the panel.
    func open(with texts: String...) async throws {
        for text in texts { try await store.save(text) }
        await open()
    }

    var texts: [String] { model.clips.map(\.excerpt) }

    /// The texts of what is selected, in the order it was chosen.
    var selected: [String] {
        model.selection.compactMap { id in model.clips.first { $0.id == id }?.excerpt }
    }

    func id(_ text: String) throws -> Int64 { try #require(model.clips.first { $0.excerpt == text }).id }

    func select(_ texts: String...) throws {
        for (index, text) in texts.enumerated() { model.select(try id(text), extending: index > 0, range: false) }
    }

    /// The texts that were put on the clipboard.
    var written: [String] {
        mac.written.map { written in
            written.forms.filter { $0.type == "public.utf8-plain-text" }
                .map { String(data: $0.data, encoding: .utf8) ?? "" }.joined()
        }
    }

    /// Copies something that can't be saved: a long text goes into a folder that takes nothing.
    func stopSaving() async throws {
        let folder = store.directory.appending(path: "Blobs")
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        mac.copy(String(repeating: "lost ", count: 20_000))
        await recorder.check()
    }

    /// Keeps the store busy until ``StoreHarness/letGo()``, by saving "busy".
    func keepStoreBusy() async -> Task<Void, any Error> {
        store.hold()
        var isOver = false
        let busy = Task {
            defer { isOver = true }
            _ = try await store.save("busy")
        }
        // A store that fails at any change is never held up by this one.
        _ = await waitUntil { store.isHolding || isOver }
        return busy
    }
}

/// Whoever waits at it goes on once it is open.
@MainActor
final class Gate {
    /// How many came to it.
    private(set) var waiting = 0
    private var isOpen = false

    func wait() async {
        waiting += 1
        while !isOpen { await Task.yield() }
    }

    func open() { isOpen = true }
    func close() { isOpen = false }
}

extension PanelModel {
    /// Opens it and waits for the list.
    func willOpen(from app: pid_t?) async { await begin(from: app).value }
}
