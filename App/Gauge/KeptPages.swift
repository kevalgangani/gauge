import SwiftUI

/// Shows one of several pages that belong together, such as the tabs of a module. Each is built once and
/// then kept: building a form takes about a tenth of a second, which one would feel at every change. Those
/// that haven't been open yet are built while nothing else happens, so the first change is as quick.
///
/// All of them are in the window, because macOS lays out a page anew that is put there. Those that aren't
/// open are hidden: they aren't drawn, and neither the keyboard nor VoiceOver reaches them. Each takes about
/// 10 MB, so pages that don't belong to the open one go, and when the window is closed all but that one do.
///
/// A page is made only once, so it has to look up what can change about it by itself.
struct KeptPages<ID: Hashable, Page: View>: NSViewRepresentable {
    let open: ID
    /// The pages that belong together, with the open one.
    let all: [ID]
    @ViewBuilder let page: (ID) -> Page

    func makeNSView(context: Context) -> KeptPagesView<ID, Page> { KeptPagesView() }

    func updateNSView(_ view: KeptPagesView<ID, Page>, context: Context) {
        view.show(open, of: all, page: page)
    }

    static func dismantleNSView(_ view: KeptPagesView<ID, Page>, coordinator: ()) { view.stopPreparing() }
}

/// The AppKit side of ``KeptPages``.
final class KeptPagesView<ID: Hashable, Page: View>: NSView {
    private var pages: [ID: NSHostingView<Page>] = [:]
    private var open: ID?
    private var all: [ID] = []
    private var page: ((ID) -> Page)?
    private var preparation: Task<Void, Never>?
    private var visibility: NSKeyValueObservation?

    func show(_ id: ID, of all: [ID], page: @escaping (ID) -> Page) {
        self.all = all
        self.page = page
        if id != open {
            let last = open.flatMap { pages[$0] }
            open = id
            let new = view(id, page: page)
            new.frame = bounds
            new.isHidden = false
            last?.isHidden = true
        }
        prepare()
    }

    func stopPreparing() { preparation?.cancel() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        visibility = window?.observe(\.isVisible) { [weak self] window, _ in
            MainActor.assumeIsolated {
                if window.isVisible { self?.prepare() } else { self?.keepOnlyTheOpenOne() }
            }
        }
        prepare()
    }

    /// Lets go of the pages that are no longer needed and builds the missing ones, one after the other and
    /// with time for everything else before each.
    private func prepare() {
        preparation?.cancel()
        guard let page, window?.isVisible == true, Set(pages.keys) != Set(all) else { return }
        preparation = Task { [weak self] in
            for id in self?.all ?? [] where self?.pages[id] == nil {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self else { return }
                keep(where: all.contains)
                view(id, page: page).layoutSubtreeIfNeeded()
            }
            if !Task.isCancelled, let self { keep(where: all.contains) }
        }
    }

    private func keepOnlyTheOpenOne() {
        preparation?.cancel()
        keep { _ in false }
    }

    /// Lets go of every page but the open one and those needed.
    private func keep(where isNeeded: (ID) -> Bool) {
        for (id, view) in pages where !isNeeded(id) && id != open {
            view.removeFromSuperview()
            pages[id] = nil
        }
    }

    private func view(_ id: ID, page: (ID) -> Page) -> NSHostingView<Page> {
        if let known = pages[id] { return known }
        let view = NSHostingView(rootView: page(id))
        // The window decides how large a page is.
        view.sizingOptions = []
        view.frame = bounds
        view.isHidden = true
        addSubview(view)
        pages[id] = view
        return view
    }

    /// Only the open page follows the window. The others would be laid out at every step of it for nothing.
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        open.flatMap { pages[$0] }?.frame = bounds
    }
}
