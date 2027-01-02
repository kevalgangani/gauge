import AppKit
import Observation

/// The icons and names of the apps that items are from. They are read from the disk away from the main thread, once
/// for each app.
@MainActor
@Observable
final class AppIcons {
    struct App: Sendable {
        let name: String?
        let icon: CGImage?
    }

    /// The side of an icon in points, and how many pixels are made of each.
    nonisolated static let side: CGFloat = 16
    private nonisolated static let scale: CGFloat = 2

    private(set) var apps: [String: App] = [:]
    /// The ids in ``apps``, the one used last at the end.
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private let limit: Int
    @ObservationIgnored private let find: @Sendable (String) async -> App?

    /// Keeps at most `limit` apps. `find` gives the app with a bundle id, or nil when it isn't on this Mac.
    init(limit: Int = 64, find: @escaping @Sendable (String) async -> App? = AppIcons.find) {
        self.limit = limit
        self.find = find
    }

    /// Views hear of a change once it is there, see `ObservationRegistrar.store`.
    nonisolated func withMutation<Member, Result>(
        keyPath: KeyPath<AppIcons, Member>, _ change: () throws -> Result
    ) rethrows -> Result { try _$observationRegistrar.store(change, thenTellOf: keyPath, in: self) }

    /// Finds the app with this bundle id, unless that was done.
    func load(_ id: String) async {
        if apps[id] != nil {
            order.removeAll { $0 == id }
            order.append(id)
            return
        }
        guard loading.insert(id).inserted else { return }
        defer { loading.remove(id) }
        // One that isn't here any more is not looked for at each card.
        let app = await find(id) ?? App(name: nil, icon: nil)
        order.append(id)
        var all = apps
        all[id] = app
        if order.count > limit { all[order.removeFirst()] = nil }
        apps = all
    }

    /// What the app of `source` is called; nil when nobody knows.
    func name(of source: ClipSource) -> String? {
        if source.isOtherDevice { return String(localized: "Another device", bundle: .module) }
        return source.name ?? source.bundleID.flatMap { apps[$0]?.name }
    }

    func icon(of source: ClipSource) -> CGImage? {
        source.isOtherDevice ? nil : source.bundleID.flatMap { apps[$0]?.icon }
    }

    @concurrent private nonisolated static func find(_ id: String) async -> App? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path(percentEncoded: false))
        let pixels = Int(side * scale)
        let icon = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        var frame = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        let image = icon.cgImage(forProposedRect: &frame, context: nil, hints: nil)
        let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        if let image { context?.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels)) }
        let suffix = ".app"
        return App(
            name: name.hasSuffix(suffix) ? String(name.dropLast(suffix.count)) : name, icon: context?.makeImage())
    }
}
