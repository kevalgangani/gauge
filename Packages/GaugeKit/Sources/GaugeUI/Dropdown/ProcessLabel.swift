import AppKit
import SwiftUI
import SystemKit

/// Remembers each row's icon so ticks and scrolling don't query AppKit again.
///
/// ``ProcessSection`` calls ``retain(_:)`` with the rows it shows, so entries for exited
/// processes are dropped. As a backstop the cache empties itself once it holds `limit` icons.
@MainActor
public final class ProcessIconCache {
    /// The cache every list of apps and processes uses.
    public static let shared = ProcessIconCache()

    private let limit: Int
    private var icons: [ProcessSubject.RowID: NSImage] = [:]
    private lazy var genericIcon = NSWorkspace.shared.icon(for: .unixExecutable)

    /// Creates an empty cache that holds at most `limit` icons.
    public init(limit: Int = 256) {
        self.limit = max(limit, 1)
    }

    /// The number of cached icons.
    var count: Int { icons.count }

    /// The app's icon, or the shared generic executable icon for daemons and exited processes.
    public func icon(for id: ProcessSubject.RowID) -> NSImage {
        if let cached = icons[id] {
            return cached
        }
        if icons.count >= limit {
            icons.removeAll(keepingCapacity: true)
        }
        let icon =
            switch id {
            case .app(let path): NSWorkspace.shared.icon(forFile: path)
            case .process(let pid, _): NSRunningApplication(processIdentifier: pid)?.icon ?? genericIcon
            }
        icons[id] = icon
        return icon
    }

    /// The icon of the app running as `pid`, for lists that have no ``ProcessSubject``, such as the
    /// App Switcher's.
    public func icon(for pid: Int32) -> NSImage {
        icon(for: .process(pid: pid, startedAt: nil))
    }

    /// Drops every cached icon whose id isn't in `ids`.
    public func retain(_ ids: some Sequence<ProcessSubject.RowID>) {
        let live = Set(ids)
        icons = icons.filter { live.contains($0.key) }
    }
}

/// The icon and name of an app or process.
struct ProcessLabel: View {
    /// The height of one row, set by its 18 pt icon.
    static let rowHeight: CGFloat = 18

    let subject: ProcessSubject

    var body: some View {
        HStack(spacing: 7) {
            Image(nsImage: ProcessIconCache.shared.icon(for: subject.id))
                .resizable()
                .frame(width: Self.rowHeight, height: Self.rowHeight)
                .accessibilityHidden(true)
            Text(verbatim: subject.name).lineLimit(1).truncationMode(.tail)
        }
    }
}

/// What can be done with an app or process, as the items of its context menu or VoiceOver's actions.
struct ProcessMenuItems: View {
    let subject: ProcessSubject
    /// Whether a line sets the items that end the process apart.
    let dividesQuitting: Bool
    var actions = ProcessActions.shared

    var body: some View {
        let offered = ProcessAction.offered(for: subject)
        ForEach(offered, id: \.self) { action in
            if dividesQuitting, action == offered.first(where: \.endsProcess), action != offered.first {
                Divider()
            }
            Button {
                actions.perform(action, on: subject)
            } label: {
                Text(action.title(for: subject))
            }
        }
    }
}
