import Foundation

/// Where apps really are on disk, with symbolic links followed, as macOS names the programs that
/// run.
///
/// Following links reads the disk, and an app on a network share that is gone can keep whoever
/// asks waiting for minutes. So each place is asked about once, never on the main thread, and
/// counts as it is given until there is an answer.
@MainActor
final class BundlePlaces {
    /// Called when a place turned out to be another than was given.
    var onChange: (() -> Void)?

    /// The real path of each place asked about, or its own until that is known.
    private var paths: [URL: String] = [:]
    private let follow: @Sendable (URL) -> String

    init(follow: @escaping @Sendable (URL) -> String = { $0.resolvingSymlinksInPath().path }) {
        self.follow = follow
    }

    /// The path of `bundle` as far as it is known. Never waits.
    func path(of bundle: URL) -> String {
        if let known = paths[bundle] { return known }
        let given = bundle.path
        paths[bundle] = given
        // Not one after the other: the first that hangs would hold up all the rest.
        DispatchQueue.global(qos: .userInitiated).async { [weak self, follow] in
            let real = follow(bundle)
            guard real != given else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.learn(real, of: bundle) } }
        }
        return given
    }

    private func learn(_ path: String, of bundle: URL) {
        paths[bundle] = path
        onChange?()
    }
}
