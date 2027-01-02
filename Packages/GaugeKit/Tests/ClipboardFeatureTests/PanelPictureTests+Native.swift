import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// What depends on the settings of macOS, and the panel without cards.
extension PanelPictureTests {
    @Test func empty() async throws {
        try await Harness.run { harness async throws in
            await harness.open()
            let model = harness.model
            try await write(glass: model, named: "panel-empty")
            model.filter = .pinned
            await model.settle()
            try await write(glass: model, named: "panel-empty-pinned")
            model.search = "rainfall"
            await model.settle()
            try await write(panel: model, named: "panel-empty-search")
            try await write(panel: model, named: "panel-empty-low", width: 996, height: 210)
        }
    }

    /// Ticks for who can't go by colors, and a gray selection while another window has the keyboard.
    @Test func selections() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            for index in [1, 2, 0] { model.select(model.clips[index].id, extending: index != 1, range: false) }
            try await write(glass: model, named: "panel-several-glass")
            try await write(
                PanelView(model: model).environment(\._accessibilityDifferentiateWithoutColor, true),
                named: "panel-several-ticks", size: PanelViewTests.size)
            model.hasKeyboard = false
            try await write(glass: model, named: "panel-several-not-in-use")
        }
    }

    /// With "Show scroll bars: Always" the bar takes room of its own.
    @Test func scrollBar() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let setting = #selector(getter: NSScroller.preferredScrollerStyle)
            let method = try #require(class_getClassMethod(NSScroller.self, setting))
            let always: @convention(block) (AnyClass) -> Int = { _ in NSScroller.Style.legacy.rawValue }
            let real = method_setImplementation(method, imp_implementationWithBlock(always))
            defer { method_setImplementation(method, real) }
            try await write(panel: harness.model, named: "panel-scroll-bar", width: 996)
        }
    }
}
