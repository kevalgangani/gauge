import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Clipboard's Settings pages, with a made-up Mac and a history in a temporary folder.
@MainActor
final class SettingsPages {
    /// Apps that are all installed, at "/Applications/<name>.app", with "com.example.<name>" for an identifier.
    struct Applications: ApplicationResolving {
        var installed = ["Notebook", "Vault"]

        func application(bundleID: String) -> ResolvedApplication? {
            installed.first { bundleID == "com.example.\($0)" }.map {
                ResolvedApplication(
                    id: bundleID, name: $0, url: Self.url(of: $0),
                    icon: NSWorkspace.shared.icon(for: .applicationBundle))
            }
        }

        func bundleID(ofAppAt url: URL) -> String? { "com.example.\(url.deletingPathExtension().lastPathComponent)" }
        func open(_ app: ResolvedApplication) {}
        static func url(of name: String) -> URL { URL(filePath: "/Applications/\(name).app") }
    }

    let harness: RecorderHarness
    let edge: EdgeHarness
    private(set) var tool: Clipboard
    /// What the user chooses when asked for apps.
    var chosenApps: [String] = []
    private(set) var accessibilityOpened = 0
    /// What a notice on the screen would say.
    private(set) var notices: [ClipboardNotice] = []
    private var windows: [NSWindow] = []

    var settings: ClipboardSettings { harness.settings }
    var store: ClipStore { harness.store.store }

    /// Runs `body` with a tool whose panel never shows.
    static func run(
        isOn: Bool = true, access: PasteboardAccess = .allowed, dock: EdgeDesktop.Dock = EdgeDesktop.Dock(),
        _ body: @MainActor (SettingsPages) async throws -> Void
    ) async throws {
        try await RecorderHarness.run(isOn: isOn, access: access) { harness in
            let pages = SettingsPages(harness, dock: dock)
            try await body(pages)
            for window in pages.windows { window.close() }
        }
    }

    private init(_ harness: RecorderHarness, dock: EdgeDesktop.Dock) {
        self.harness = harness
        let edge = EdgeHarness()
        edge.dock = dock
        self.edge = edge
        tool = Clipboard(settings: harness.settings, readText: { _ in nil })
        tool = Clipboard(
            settings: harness.settings, recorder: harness.recorder,
            paster: Paster(
                mac: harness.mac.mac, settings: harness.settings, show: { self.notices.append($0) }, hide: {}),
            desktop: PanelDesktop(takeKeys: { _ in }), queueDesktop: MadeUpDesktop().desktop, edgeDesktop: edge.desktop,
            pages: PageDesktop(
                hasPastePermission: true, openAccessibility: { self.accessibilityOpened += 1 },
                chooseApps: { self.chosenApps.map(Applications.url(of:)) }, applications: Applications()),
            readText: { _ in nil })
    }

    /// A page as Settings has it, high enough for all its rows, in a window that nobody sees.
    func open(_ tab: String) throws -> HostedView {
        let page = HostedView(form: try #require(tool.tabs.first { $0.id == tab }).content)
        page.window.setContentSize(CGSize(width: 680, height: 1_500))
        page.window.setFrameOrigin(CGPoint(x: -6_000, y: 200))
        ActiveApp.show(page.window)
        windows.append(page.window)
        return page
    }
}

extension HostedView {
    /// All that VoiceOver reads of the page.
    func texts() async throws -> [String] { try await elements().map(\.spoken).filter { !$0.isEmpty } }

    /// Waits until something on the page says `text`, and returns whether it did.
    func says(_ text: String) async throws -> Bool {
        try await elements { $0.contains { $0.spoken.contains(text) } }.contains { $0.spoken.contains(text) }
    }

    /// Waits until nothing on the page says `text` any more.
    func stopsSaying(_ text: String) async throws -> Bool {
        try await !elements { !$0.contains { $0.spoken.contains(text) } }.contains { $0.spoken.contains(text) }
    }

    /// The control with this name, or the one in the row with this name, once it is there.
    func control(_ role: NSAccessibility.Role, _ label: String) async throws -> AccessibilityElement {
        func find(_ elements: [AccessibilityElement]) -> AccessibilityElement? {
            let isControl = { (element: AccessibilityElement) in element.role == role.rawValue }
            return elements.first { isControl($0) && $0.label.hasPrefix(label) }
                // A switch has no name of its own here; it comes after the row's texts.
                ?? elements.drop { $0.text != label }.first(where: isControl)
        }
        return try #require(find(try await elements { find($0) != nil }), "\(label)")
    }
}

extension HostedView {
    /// Types `text` in place of what is in the field called `label` of `window`, or of this one.
    func type(_ text: String, into label: String, of window: NSWindow? = nil) async throws {
        let window = window ?? self.window
        func field(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(field(in:)).first
        }
        let found = try #require(window.contentView.flatMap(field(in:)), "\(label)")
        window.makeFirstResponder(found)
        let editor = try #require(found.currentEditor() as? NSTextView)
        editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
        _ = try await elements()
    }
}

/// Waits until `condition` holds, at most ten seconds, and returns whether it does.
@MainActor func eventually(_ condition: () async throws -> Bool) async throws -> Bool {
    for _ in 0..<1_000 {
        if try await condition() { return true }
        try await Task.sleep(for: .milliseconds(10))
    }
    return false
}

/// Presses a button of a dialog over `page`, and waits until that is closed.
@MainActor func answer(_ question: NSWindow, _ button: String, on page: HostedView) async {
    AccessibilityElement(of: question).first(.button, label: button)?.press()
    // What it does may have to come first, and that can't while the press runs a loop of its own.
    #expect(await waitUntil { page.window.attachedSheet == nil }, "\(button)")
}
