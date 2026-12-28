import Foundation
import GaugeUI

/// The icon in the menu bar: it starts Copy Text without its shortcut, takes screenshots, and lists the texts
/// copied last.
extension CopyText: MenuBarTool {
    /// How many characters of a text the menu shows.
    private static let titleLength = 40

    /// Whether the icon is there. It is also while the tool is off, as its menu turns it on.
    public var isInMenuBar: Bool {
        get { settings.showsInMenuBar }
        set { settings.showsInMenuBar = newValue }
    }

    /// Its place in the menu bar order.
    public var menuBarID: String { "tool.copyText" }

    /// The tool's icon in Settings too.
    public var menuBarSymbolName: String { "text.viewfinder" }

    /// The icon's name.
    public var menuBarTitle: LocalizedStringResource { LocalizedStringResource("Copy Text", bundle: .copyTextFeature) }

    /// The menu's lines.
    public var menu: [ToolMenuEntry] {
        let copy = ToolMenuEntry.action(
            title: String(localized: "Copy Text", bundle: .module), shortcutID: Self.shortcutID,
            run: { [weak self] in Task { await self?.copyFromMenu() } })
        let start: [ToolMenuEntry] = [
            copy,
            .separator,
            screenshot(String(localized: "Capture Area", bundle: .module), .area),
            screenshot(String(localized: "Capture Window", bundle: .module), .window),
            screenshot(String(localized: "Capture Full Screen", bundle: .module), .screen),
        ]
        guard !recent.isEmpty else { return start }
        let texts = recent.map { text in
            ToolMenuEntry.action(title: Self.title(of: text)) { [weak self] in self?.copyAgain(text) }
        }
        let clear = ToolMenuEntry.action(title: String(localized: "Clear", bundle: .module)) { [weak self] in
            self?.settings.recent = []
        }
        return start + [.separator, .header(String(localized: "Recently Copied", bundle: .module))] + texts + [clear]
    }

    private func screenshot(_ title: String, _ kind: Screenshot) -> ToolMenuEntry {
        .action(title: title) { [weak self] in Task { await self?.capture(kind) } }
    }

    private static func title(of text: String) -> String {
        let line = CopyTextNotice.firstLine(of: text)
        return line.count > titleLength ? line.prefix(titleLength) + "…" : line
    }

    /// The texts copied last, newest first; none unless the user wants them kept.
    var recent: [String] { settings.recent }

    /// Copies text as the shortcut does, turning the tool on first if it's off.
    func copyFromMenu() async {
        if !isEnabled { isEnabled = true }
        await run()
    }
}
