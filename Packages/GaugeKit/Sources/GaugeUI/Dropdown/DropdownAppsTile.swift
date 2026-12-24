import AppKit
import GaugeCore
import SwiftUI
import os

/// An app in a dropdown's apps row, found from its bundle identifier.
public struct ResolvedApplication: Identifiable {
    /// The bundle identifier.
    public let id: String
    /// The app's name, as Finder shows it.
    public let name: String
    /// Where the app is.
    public let url: URL
    /// The app's icon.
    public let icon: NSImage

    /// Creates an app.
    public init(id: String, name: String, url: URL, icon: NSImage) {
        self.id = id
        self.name = name
        self.url = url
        self.icon = icon
    }
}

/// Finds and opens apps by bundle identifier; ``WorkspaceApplications`` asks `NSWorkspace`,
/// tests pass a fake.
@MainActor
public protocol ApplicationResolving {
    /// The installed app with `bundleID`, or nil when none is.
    func application(bundleID: String) -> ResolvedApplication?
    /// The bundle identifier of the app bundle at `url`, or nil when it isn't one.
    func bundleID(ofAppAt url: URL) -> String?
    /// Launches `app`, or brings it to the front.
    func open(_ app: ResolvedApplication)
}

extension ApplicationResolving {
    /// The apps among `bundleIDs` that are installed, in order; the rest are left out.
    public func applications(_ bundleIDs: [String]) -> [ResolvedApplication] {
        bundleIDs.compactMap(application(bundleID:))
    }
}

/// Finds apps with `NSWorkspace`.
public struct WorkspaceApplications: ApplicationResolving {
    private nonisolated static let logger = Log.logger(category: "ui")

    /// Creates the resolver.
    public init() {}

    /// The installed app with `bundleID`, named and drawn as Finder does.
    public func application(bundleID: String) -> ResolvedApplication? {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return ResolvedApplication(
            id: bundleID,
            name: FileManager.default.displayName(atPath: url.path(percentEncoded: false))
                .replacing(/\.app$/, with: ""),
            url: url, icon: workspace.icon(forFile: url.path(percentEncoded: false)))
    }

    /// The bundle identifier in the bundle's Info.plist.
    public func bundleID(ofAppAt url: URL) -> String? {
        Bundle(url: url)?.bundleIdentifier
    }

    /// Opens the app, logging a failure.
    public func open(_ app: ResolvedApplication) {
        let id = app.id
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                Self.logger.error(
                    "Couldn't open \(id, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
    }
}

/// The apps row at the bottom of a dropdown: the icons of the apps the user chose on the
/// Dropdown tab; clicking one opens it. Shows nothing when none of them is installed.
public struct DropdownAppsTile: View {
    /// The side of one icon.
    static let iconSize: CGFloat = 28

    private let apps: [ResolvedApplication]
    private let resolver: any ApplicationResolving

    /// Creates the row for `bundleIDs`, found with `resolver`.
    public init(bundleIDs: [String], resolver: any ApplicationResolving = WorkspaceApplications()) {
        self.apps = resolver.applications(bundleIDs)
        self.resolver = resolver
    }

    /// The row, or nothing.
    public var body: some View {
        if !apps.isEmpty {
            Tile(title: DropdownSection.apps.title) {
                HStack(spacing: 8) {
                    ForEach(apps) { app in
                        Button {
                            resolver.open(app)
                        } label: {
                            Image(nsImage: app.icon)
                                .resizable()
                                .frame(width: Self.iconSize, height: Self.iconSize)
                        }
                        .buttonStyle(.plain)
                        .help(app.name)
                        .accessibilityLabel(Text(verbatim: app.name))
                        .accessibilityAction(named: Text("Open", bundle: .module)) { resolver.open(app) }
                    }
                }
            }
        }
    }
}
