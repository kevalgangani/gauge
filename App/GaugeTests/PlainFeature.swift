import GaugeCore
import GaugeUI
import SwiftUI

/// A made-up module that shows and does nothing. A test's own module says only what its test is about.
@MainActor
protocol PlainFeature: Feature {}

extension PlainFeature {
    static var symbolName: String { "circle" }
    var isAvailable: Bool { true }
    var menuBarItems: [MenuBarItem] { [] }
    var detailView: AnyView { AnyView(EmptyView()) }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
