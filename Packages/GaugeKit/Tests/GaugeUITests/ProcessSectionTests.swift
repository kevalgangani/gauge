import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import SystemKit
import Testing

@testable import GaugeUI

@Suite(.survivesRunLoopStops) @MainActor struct ProcessSectionTests {
    private typealias Row = ProcessListRow<Double>

    private static let identity = ProcessIdentity(pid: 10, startedAt: 1)

    private func row(
        _ name: String, _ value: Double, members: Int = 0, quits: [ProcessIdentity] = [identity]
    ) -> Row {
        let path = "/Applications/\(name).app"
        let subject = ProcessSubject(
            id: .app(path: path), name: name, appPath: path, filePath: path, showTargets: [Self.identity],
            quitTargets: quits)
        let breakdown = ProcessBreakdown(
            members: (0..<min(members, 3)).map { .init(id: Int32($0), name: "\(name) helper \($0)", value: 0.1) },
            otherCount: max(members - 3, 0), otherValue: members > 3 ? 0.05 : nil)
        return Row(subject: subject, value: value, breakdown: breakdown)
    }

    private func section(
        _ rows: [Row], state: LoadState = .ready, columns: Int = 1,
        actions: ProcessActions = ProcessActions(control: FakeProcessControl(running: [identity]))
    ) -> some View {
        let titles: [LocalizedStringResource] = ["Down", "Up"]
        var section = ProcessSection(
            title: "Top processes", rows: rows,
            columns: titles.prefix(columns).map { title in
                ProcessColumn(title: title) { $0.formatted(.percent.precision(.fractionLength(0))) }
            },
            loadState: state, emptyText: "Nothing is running", note: "Your own processes only.")
        section.actions = actions
        return section
    }

    private func spoken(_ view: some View, open: String? = nil) async throws -> [String] {
        let selection = DisclosureSelection(openID: open)
        return try await HostedView(view.environment(\.disclosureSelection, selection)).elements().map(\.spoken)
    }

    // MARK: Which rows

    @Test func theRowsKeepTheirOrder() {
        let rows = [row("Xcode", 1.4), row("Safari", 0.4)]
        let shown = ProcessSection.displayed(rows, open: rows[1])
        #expect(shown.map(\.subject.name) == ["Xcode", "Safari"])
        #expect(ProcessSection.displayed(rows, open: nil).count == 2)
    }

    @Test func anOpenRowThatDroppedOutStaysAtTheEnd() {
        let shown = ProcessSection.displayed([row("Xcode", 1.4), row("Safari", 0.4)], open: row("Mail", 0.1))
        #expect(shown.map(\.subject.name) == ["Xcode", "Safari", "Mail"])
    }

    /// The open row's place in the list can be taken while the dropdown is on screen.
    @Test func theOpenRowIsRememberedUntilItIsClosed() async throws {
        let model = RowsModel(rows: [row("Xcode", 1.4), row("Mail", 0.1)])
        let selection = DisclosureSelection()
        let tree = HostedView(
            RowsView(model: model) { section($0) }.environment(\.disclosureSelection, selection))
        try #require(try await tree.element("Mail")).press()
        model.rows = [row("Xcode", 1.4), row("Safari", 0.4)]
        let isOpen = { (row: AccessibilityElement) in row.label.hasPrefix("Mail") && row.text == "Expanded" }
        let shown = try await tree.elements {
            $0.contains(where: isOpen) && $0.contains { $0.label.hasPrefix("Safari") }
        }
        #expect(shown.contains(where: isOpen))
        try #require(shown.first(where: isOpen)).press()
        let closed = try await tree.elements { !$0.contains { $0.label.hasPrefix("Mail") } }
        #expect(!closed.contains { $0.label.hasPrefix("Mail") })
    }

    /// Only while it is open: any other row, of any section, takes its place away.
    @Test func openingAnotherRowForgetsTheOneThatDroppedOut() async throws {
        let mail = row("Mail", 0.1)
        let model = RowsModel(rows: [mail])
        let selection = DisclosureSelection(openID: mail.subject.disclosureID)
        let tree = HostedView(
            RowsView(model: model) { section($0) }.environment(\.disclosureSelection, selection))
        #expect(try await tree.element("Mail") != nil)
        model.rows = [row("Safari", 0.4)]
        #expect(try await tree.element("Mail") != nil)
        selection.toggle("a row of another section")
        #expect(try await tree.element("Mail") == nil)
    }

    /// What it shows is from before it dropped out.
    @Test func aRowThatDroppedOutIsDimmed() async throws {
        let mail = row("Mail", 0.88)
        func darkest(rows: [Row]) async throws -> CGFloat {
            let selection = DisclosureSelection(openID: mail.subject.disclosureID)
            selection.openContent = mail
            let tree = HostedView(
                section(rows).environment(\.disclosureSelection, selection).background(.white))
            let image = try #require(try await tree.picture())
            let element = try #require(try await tree.element("Mail"))
            let height = tree.window.frame.height
            let scale = CGFloat(image.pixelsWide) / image.size.width
            var darkest: CGFloat = 1
            for row in Int((height - element.frame.maxY) * scale)..<Int((height - element.frame.minY) * scale) {
                for column in Int(270 * scale)..<Int(305 * scale) {
                    let color = image.colorAt(x: column, y: row)?.usingColorSpace(.sRGB)
                    darkest = min(darkest, color?.brightnessComponent ?? 1)
                }
            }
            return darkest
        }
        let current = try await darkest(rows: [mail])
        let old = try await darkest(rows: [])
        #expect(current < 0.6)
        #expect(old > current + 0.1)
    }

    // MARK: What a row shows

    @Test func anOpenRowNamesItsProcessesAndOffersItsActions() async throws {
        let xcode = row("Xcode", 1.42, members: 5)
        let texts = try await spoken(section([xcode, row("Mail", 0.02)]), open: xcode.subject.disclosureID)
        #expect(
            texts == [
                "Top processes", "Process, Down", "Xcode, 142%, Expanded", "Xcode helper 0, 10%",
                "Xcode helper 1, 10%", "Xcode helper 2, 10%", "2 others, 5%", "Show", "Show in Finder", "Quit",
                "Force Quit", "Mail, 2%, Collapsed", "Your own processes only.",
            ])
    }

    @Test func oneOtherIsCountedInTheSingular() async throws {
        let xcode = row("Xcode", 1.42, members: 4)
        #expect(try await spoken(section([xcode]), open: xcode.subject.disclosureID).contains("1 other, 5%"))
    }

    @Test func severalColumnsAreReadWithTheirNames() async throws {
        let texts = try await spoken(section([row("Safari", 0.5)], columns: 2))
        #expect(texts.contains("Process, Down, Up"))
        #expect(texts.contains("Safari, Down 50%, Up 50%, Collapsed"))
    }

    @Test func aProtectedAppOffersNoQuitting() async throws {
        let finder = row("WindowServer", 0.2, quits: [])
        let texts = try await spoken(section([finder]), open: finder.subject.disclosureID)
        #expect(texts.contains("Show in Finder"))
        #expect(!texts.contains("Quit") && !texts.contains("Force Quit"))
    }

    /// Nothing is known of it, so there is nothing behind it.
    @Test func aRowWithNothingToShowDoesNotOpen() async throws {
        let plain = Row(subject: ProcessSubject(pid: 7, name: "launchd"), value: 0.1)
        #expect(try await spoken(section([plain])).contains("launchd, 10%"))
    }

    /// A right click anywhere on the row, asked for as macOS does.
    @Test func aRightClickOffersTheActions() async throws {
        let tree = HostedView(
            section([row("Mail", 0.1)]).environment(\.disclosureSelection, DisclosureSelection()))
        let frame = try #require(try await tree.element("Mail")).frame
        let window = tree.window
        func titles(at point: CGPoint) throws -> [String]? {
            let click = try #require(
                NSEvent.mouseEvent(
                    with: .rightMouseDown, location: window.convertPoint(fromScreen: point), modifierFlags: [],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: 1))
            return window.contentView?.menu(for: click)?.items.filter { !$0.isSeparatorItem }.map(\.title)
        }
        let actions = ["Show", "Show in Finder", "Quit", "Force Quit…"]
        #expect(try titles(at: CGPoint(x: frame.minX + 12, y: frame.midY)) == actions)
        #expect(try titles(at: CGPoint(x: frame.maxX - 12, y: frame.midY)) == actions)
        // Not above the list, on the section's title.
        #expect(try titles(at: CGPoint(x: frame.midX, y: window.frame.maxY - 12)) == nil)
    }

    /// The right-click menu's items, which VoiceOver has as actions, keep their titles.
    @Test func theMenuStays() async throws {
        let several = row("Xcode", 1, quits: [Self.identity, ProcessIdentity(pid: 11, startedAt: 1)])
        let tree = HostedView(
            section([several]).environment(\.disclosureSelection, DisclosureSelection()))
        let actions = try #require(try await tree.element("Xcode")).actionNames
        #expect(actions == ["Show", "Show in Finder", "Quit…", "Force Quit…"])
    }

    // MARK: Actions

    @Test func quittingClosesTheRow() async throws {
        let control = FakeProcessControl(running: [Self.identity])
        let mail = row("Mail", 0.1)
        let selection = DisclosureSelection(openID: mail.subject.disclosureID)
        let tree = HostedView(
            section([mail], actions: ProcessActions(control: control)).environment(\.disclosureSelection, selection))
        try #require(try await tree.elements().first { $0.label == "Quit" }).press()
        #expect(control.calls == [.quit(10)])
        #expect(selection.openID == nil)
    }

    /// An open row stays when its process has dropped out of the list, perhaps because it ended.
    @Test(arguments: ["Quit", "Force Quit"])
    func quittingWhatHasAlreadyEndedClosesTheRow(button: String) async throws {
        let control = FakeProcessControl(running: [])
        let mail = row("Mail", 0.1)
        let selection = DisclosureSelection(openID: mail.subject.disclosureID)
        let tree = HostedView(
            section([mail], actions: ProcessActions(control: control)).environment(\.disclosureSelection, selection))
        try #require(try await tree.elements().first { $0.label == button }).press()
        #expect(control.calls.isEmpty)
        #expect(selection.openID == nil)
    }

    @Test func aNoToForceQuitLeavesTheRowOpen() async throws {
        let control = FakeProcessControl(running: [Self.identity])
        control.answer = false
        let mail = row("Mail", 0.1)
        let selection = DisclosureSelection(openID: mail.subject.disclosureID)
        let tree = HostedView(
            section([mail], actions: ProcessActions(control: control)).environment(\.disclosureSelection, selection))
        try #require(try await tree.element("Force Quit")).press()
        #expect(control.calls == [.ask("Mail", count: 1, force: true)])
        #expect(selection.openID == mail.subject.disclosureID)
    }

    // MARK: Without rows

    @Test func statesWithoutRowsSaySo() async throws {
        #expect(try await spoken(section([])).contains("Nothing is running"))
        #expect(try await spoken(section([], state: .unavailable)).contains("No data"))
        #expect(try await spoken(section([], state: .loading)).contains { $0.contains("Loading") })
    }

    /// Set GAUGE_RENDER_DIR to write processes-{light,dark}.png and processes-two-columns-{light,dark}.png.
    @Test func rendersTheSection() throws {
        try ViewRenderer.write(ProcessPreviewData.cpu, named: "processes", width: 320)
        try ViewRenderer.write(ProcessPreviewData.network, named: "processes-two-columns", width: 320)
    }
}

@MainActor @Observable private final class RowsModel {
    var rows: [ProcessListRow<Double>]
    init(rows: [ProcessListRow<Double>]) { self.rows = rows }
}

private struct RowsView<Content: View>: View {
    let model: RowsModel
    let content: ([ProcessListRow<Double>]) -> Content
    var body: some View { content(model.rows) }
}
