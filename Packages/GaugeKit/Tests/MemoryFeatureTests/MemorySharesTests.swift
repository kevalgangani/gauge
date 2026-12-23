import AppKit
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import MemoryFeature

@Suite @MainActor struct MemorySharesTests {
    private let gib: UInt64 = 1 << 30
    private let fixtureUsage = memoryUsage(from: fixtureStatistics(), physicalBytes: fixturePhysicalBytes)

    private func usage(app: UInt64, wired: UInt64, compressed: UInt64, physical: UInt64) -> MemoryUsage {
        let used = app + wired + compressed
        return MemoryUsage(
            physicalBytes: physical, appBytes: app, wiredBytes: wired, compressedBytes: compressed, cachedBytes: 0,
            usedBytes: used, usedFraction: min(Double(used) / Double(max(physical, 1)), 1))
    }

    private func numbers(_ shares: MemoryShares) -> [Int] {
        [shares.app, shares.wired, shares.compressed, shares.free]
    }

    // MARK: - Shares

    @Test func sharesOfTheFixture() throws {
        // App 4, Wired 2, Compressed 1 of 16 GiB: 25%, 12.5% and 6.25%, 43.75% used.
        let shares = try #require(MemoryShares(fixtureUsage))
        #expect(numbers(shares) == [25, 13, 6, 56])
    }

    /// Users compare the legend with the ring, so it may never be off by the odd 1%.
    @Test func sharesAlwaysAddUpToTheRing() throws {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<5_000 {
            let physical = [8, 16, 24, 36, 64, 128].randomElement(using: &generator)! * gib
            let app = UInt64.random(in: 0...physical * 6 / 10, using: &generator)
            let wired = UInt64.random(in: 0...physical * 2 / 10, using: &generator)
            let compressed = UInt64.random(in: 0...physical * 2 / 10, using: &generator)
            let usage = usage(app: app, wired: wired, compressed: compressed, physical: physical)
            let shares = try #require(MemoryShares(usage))
            #expect(Formatters.percent(Double(shares.used) / 100) == Formatters.percent(usage.usedFraction))
            #expect(shares.used + shares.free == 100)
            for (share, bytes) in [(shares.app, app), (shares.wired, wired), (shares.compressed, compressed)] {
                #expect(abs(Double(share) - Double(bytes) / Double(physical) * 100) <= 1.5)
            }
        }
    }

    @Test func partsLargerThanMemoryAreScaledToFit() throws {
        let shares = try #require(
            MemoryShares(usage(app: 12 * gib, wired: 4 * gib, compressed: 4 * gib, physical: 16 * gib)))
        #expect(numbers(shares) == [60, 20, 20, 0])
    }

    @Test func unknownMemoryHasNoShares() {
        #expect(MemoryShares(usage(app: 0, wired: 0, compressed: 0, physical: 0)) == nil)
    }

    /// With inactive memory counted as free, only the active part of App is in the stack.
    @Test func inactiveMemoryCountedAsFreeLeavesTheStack() throws {
        let usage = memoryUsage(
            from: fixtureStatistics(activePages: 131_072), physicalBytes: fixturePhysicalBytes,
            countsInactiveAsFree: true)
        #expect(usage.appBytes == 4 * gib)
        #expect(usage.usedAppBytes == 2 * gib)
        let shares = try #require(MemoryShares(usage))
        #expect(Formatters.percent(Double(shares.used) / 100) == Formatters.percent(usage.usedFraction))
    }
}
