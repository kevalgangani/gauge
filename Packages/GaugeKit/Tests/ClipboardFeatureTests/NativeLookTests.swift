import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins where the panel looks and acts as macOS's own windows do.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct NativeLookTests {
    private func host(_ model: PanelModel, height: CGFloat = 338) -> HostedView {
        HostedView(PanelView(model: model).frame(height: height), width: 1_412)
    }

    // MARK: Menus

    /// From macOS 27 on a menu leaves pictures out unless they are asked for.
    @Test func theMenuShowsTheColorsOfCollections() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let menu = ClipMenu(model: harness.model, ids: harness.model.selection).menu()
            let travel = try #require(menu.items.first { $0.title == "Travel" })
            #expect(travel.image != nil)
            if #available(macOS 27, *) { #expect(travel.preferredImageVisibility == .visible) }
        }
    }

    /// What ⌘K shows is the whole of what there is, and a click asks for what this card can do.
    @Test func aClickLeavesOutWhatCantBeDone() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            #expect(await waitUntil { !model.missing.isEmpty })
            model.select(try #require(model.missing.first), extending: false, range: false)
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: .borderless, backing: .buffered,
                defer: true)
            window.isReleasedWhenClosed = false
            var menus: [NSMenu] = []
            for place in [nil, CGPoint(x: 20, y: 20)] {
                ClipMenu.open(for: model, in: window, at: place) { menu, _, _ in menus.append(menu) }
                #expect(await waitUntil { menus.count == (place == nil ? 1 : 2) })
            }
            func off(_ menu: NSMenu) -> [String] {
                menu.items.filter { !$0.isEnabled && $0.action != nil }.map(\.title)
            }
            #expect(off(menus[0]).count == 6)
            // macOS leaves these two in every menu, so they are always at their place.
            #expect(off(menus[1]) == ["Paste", "Copy"])
            let lines = menus[1].items.map(\.isSeparatorItem)
            #expect(lines.first == false && lines.last == false && !zip(lines, lines.dropFirst()).contains { $0 && $1 })
            #expect(menus[1].items.first { $0.title == "Copy" }?.keyEquivalent == "c")
        }
    }

    // MARK: Cards

    /// How many points of a card, in `area` of it, have the accent color.
    private func accent(_ state: CardState, in area: CGRect, _ look: (CardView) -> some View) throws -> Int {
        let card = CardView(
            clip: SampleClips.clip(.text, "a"), state: state, matching: "", now: SampleClips.now)
        let view = look(card).padding(6)
        let picture = try #require(ViewRenderer.image(of: view, width: 238, height: 248, isDark: false))
        let accent = try #require(NSColor.controlAccentColor.usingColorSpace(.sRGB))
        var count = 0
        for x in Int(area.minX)..<Int(area.maxX) {
            for y in Int(area.minY)..<Int(area.maxY) {
                let color = try #require(picture.colorAt(x: x * 2, y: y * 2)?.usingColorSpace(.sRGB))
                let difference =
                    abs(color.redComponent - accent.redComponent) + abs(color.greenComponent - accent.greenComponent)
                    + abs(color.blueComponent - accent.blueComponent)
                if difference < 0.15 { count += 1 }
            }
        }
        return count
    }

    /// The ring alone says it, as the highlight does elsewhere.
    @Test func onlyWhoCantTellColorsGetsTicks() throws {
        let corner = CGRect(x: 200, y: 12, width: 26, height: 26)
        let state = CardState(mark: .selected, isOneOfSeveral: true)
        #expect(try accent(state, in: corner) { $0 } == 0)
        #expect(
            try accent(state, in: corner) { $0.environment(\._accessibilityDifferentiateWithoutColor, true) } > 100)
    }

    @Test(arguments: [CardState.Mark.focused, .selected])
    func aSelectionIsGrayWithoutTheKeyboard(_ mark: CardState.Mark) throws {
        let edge = CGRect(x: 2, y: 60, width: 6, height: 100)
        let state = CardState(mark: mark)
        #expect(try accent(state, in: edge) { $0 } >= 100)
        #expect(try accent(state, in: edge) { $0.environment(\.isPanelInUse, false) } == 0)
    }

    /// The panel can be open without the keyboard while something typed in a dialog isn't saved.
    @Test func thePanelKnowsWhetherItHasTheKeyboard() async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a")
            await harness.model.perform(.rename)
            harness.model.form?.name = "b"
            #expect(harness.model.hasKeyboard)
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            #expect(await waitUntil { !harness.model.hasKeyboard } && harness.controller.isOpen)
            harness.hasKeys = true
            harness.center.post(name: NSWindow.didBecomeKeyNotification, object: nil)
            #expect(await waitUntil { harness.model.hasKeyboard })
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            #expect(await waitUntil { !harness.model.hasKeyboard })
            harness.controller.close()
            harness.hasKeys = true
            harness.controller.open()
            #expect(harness.model.hasKeyboard)
        }
    }

    // MARK: The strip

    private func strip(in view: NSView) -> NSScrollView? { view.first(CardMenuView.self)?.enclosingScrollView }

    /// The setting "Show scroll bars" decides when it is seen.
    @Test func theStripHasAScrollBar() async throws {
        try await PanelHarness.run { harness async throws in
            for number in 1...20 { try await harness.store.save("Number \(number)") }
            await harness.open()
            let hosted = host(harness.model)
            _ = try await hosted.elements()
            let content = try #require(hosted.window.contentView)
            let strip = try #require(strip(in: content))
            #expect(strip.hasHorizontalScroller && strip.horizontalScroller != nil)
        }
    }

    /// The bar lies over the cards.
    @Test func draggingTheScrollBarDragsNoCard() async throws {
        try await WindowHarness.run { harness async throws in
            for number in 1...20 { try await harness.harness.store.save("Number \(number)") }
            try await harness.open()
            let content = try #require(harness.panel.contentView)
            _ = try await HostedView.elements(in: content) { _ in self.strip(in: content) != nil }
            let strip = try #require(strip(in: content))
            // A Mac without a trackpad has the bar below the cards instead.
            strip.scrollerStyle = .overlay
            strip.layoutSubtreeIfNeeded()
            let bar = try #require(strip.horizontalScroller)
            let place = bar.convert(CGPoint(x: 60, y: bar.bounds.midY), to: nil)
            let card = try #require(CardMenuView.card(at: place, in: content))
            #expect(!card.isUnderScrollBar(at: place))
            strip.flashScrollers()
            #expect(card.isUnderScrollBar(at: place))
            #expect(!card.isUnderScrollBar(at: CGPoint(x: place.x, y: place.y + 40)))
            // Not by the window: the bar would wait for the release itself, and take one that is for another test.
            @MainActor func follow(_ type: NSEvent.EventType, _ place: CGPoint) throws {
                let event = NSEvent.mouseEvent(
                    with: type, location: place, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1)
                #expect(try !harness.controller.followMouse(#require(event)))
            }
            try follow(.leftMouseDown, place)
            for step in 1...20 {
                try follow(.leftMouseDragged, CGPoint(x: place.x + 4 * CGFloat(step), y: place.y))
                // A drag begins once the item was read.
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(harness.drags.isEmpty)
        }
    }

    // MARK: The line of keys

    @Test func actionsIsAButtonBesideTheCount() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let found = try await host(harness.model).elements()
            let button = try #require(found.first { $0.isButton && $0.label.contains("Actions") })
            let count = try #require(found.first { $0.text == "1 item" })
            let hint = try #require(found.last { $0.spoken.contains("Select Several") })
            #expect(button.frame.maxX < count.frame.minX && count.frame.minX - button.frame.maxX < 30)
            #expect(button.frame.minX - hint.frame.maxX > 200)
            // As high as the system's buttons in a bar are, which the line leaves room for.
            #expect(button.frame.height >= 20)
            let line = HostedView(HintBar(model: harness.model), width: 1_412)
            #expect(line.window.frame.height == 35)
        }
    }

    // MARK: Dialogs

    /// The ring is the system's, which draws it only around what has the keyboard.
    @Test func theTextToEditHasTheSystemsRing() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            await harness.model.perform(.edit)
            let form = try #require(harness.model.form)
            try #require(await waitUntil { form.text != nil })
            let hosted = host(harness.model)
            _ = try await hosted.elements { $0.contains { $0.label == "Save" } }
            let content = try #require(hosted.window.contentView)
            let text = try #require(content.first(NSTextView.self) { $0 is any DialogField })
            let scroll = try #require(text.enclosingScrollView)
            #expect(scroll.focusRingType == .exterior && scroll.focusRingMaskBounds == scroll.bounds)
            // It lies around the field, so nothing may cut there. Only what is in the field has round corners.
            let ring = scroll.convert(scroll.bounds.insetBy(dx: -4, dy: -4), to: nil)
            var view: NSView? = scroll
            while let next = view {
                let cuts = next.clipsToBounds || next.layer?.masksToBounds == true || next.layer?.mask != nil
                #expect(!cuts || next.convert(next.bounds, to: nil).contains(ring), "\(type(of: next))")
                view = next.superview
            }
            let inside = try #require(scroll.contentView.layer)
            #expect(inside.masksToBounds && inside.cornerRadius == 7)
            // A scroll bar that is always there has the corners on its side.
            // One that hides itself never ends: the text gets wider, then taller, and the bar is back.
            try #require(!scroll.autohidesScrollers)
            scroll.scrollerStyle = .legacy
            scroll.layoutSubtreeIfNeeded()
            let bar = try #require(scroll.verticalScroller?.layer)
            let left: CACornerMask = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            let right: CACornerMask = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
            #expect(bar.masksToBounds && bar.cornerRadius == 7)
            #expect(inside.maskedCorners == left && bar.maskedCorners == right)
            scroll.scrollerStyle = .overlay
            scroll.layoutSubtreeIfNeeded()
            #expect(inside.maskedCorners == left.union(right))
            // Its window isn't the one in use, so nothing of the accent color is around it.
            let picture = try #require(try await hosted.picture())
            let edge = scroll.convert(CGPoint(x: 0, y: scroll.bounds.midY), to: content)
            let row = content.isFlipped ? edge.y : content.bounds.height - edge.y
            for step in -3...3 {
                let found = picture.colorAt(x: Int(edge.x * 2) + step, y: Int(row * 2))?.usingColorSpace(.sRGB)
                let color = try #require(found)
                #expect(abs(color.blueComponent - color.redComponent) < 0.1, "\(step)")
            }
        }
    }

    /// As macOS's alerts do. Its first picture tells.
    @Test(arguments: [false, true]) func aDialogComesIntoSightUnlessNothingMayMove(_ isStill: Bool) throws {
        let cover = PanelCover { Color(red: 1, green: 0, blue: 0).frame(width: 100, height: 100) }
            .environment(\._accessibilityReduceMotion, isStill)
        let picture = try #require(ViewRenderer.image(of: cover, width: 200, height: 200, isDark: false))
        let middle = try #require(picture.colorAt(x: 200, y: 200))
        #expect(middle.alphaComponent == (isStill ? 1 : 0))
    }

    // MARK: Empty

    @Test(arguments: [338.0, 200.0]) func anEmptyListFitsOnEveryScreen(_ height: Double) async throws {
        try await PanelHarness.run { harness async throws in
            await harness.open()
            harness.model.filter = .pinned
            let hosted = host(harness.model, height: height)
            let found = try await hosted.elements { $0.contains { $0.label == "Show History" } }
            let button = try #require(found.first { $0.label == "Show History" })
            let text = try #require(found.first { $0.spoken.contains("Nothing pinned") })
            #expect(found.contains { $0.spoken.contains("Pin an item to keep it until you delete it.") })
            let search = try #require(found.first { $0.label == "Search copied items" })
            let keys = try #require(found.first { $0.label.contains("Actions") })
            #expect(text.frame.maxY <= search.frame.minY && button.frame.minY >= keys.frame.maxY - 6)
        }
    }
}
