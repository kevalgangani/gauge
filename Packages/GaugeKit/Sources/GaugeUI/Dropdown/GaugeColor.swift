import AppKit
import SwiftUI

/// The one system colour for each meaning inside a dropdown (spec §5.1).
///
/// A colour always means the same thing across every feature, so use these names rather
/// than picking a colour per chart. They are SwiftUI system colours, so they adapt to
/// light, dark and Increase Contrast. Never add custom hex colours here.
public enum GaugeColor {
    /// Today in the Clock's calendar.
    public static let today = Color.red
    /// A city's day, on its Clock bar: a warm yellow, between the system's yellow and orange.
    public static let cityDay = warmYellow(light: 0.6, dark: 0.85)
    /// ``cityDay`` with Increase Contrast.
    public static let cityDayIncreased = warmYellow(light: 1, dark: 1)
    /// A city's night, on its Clock bar.
    public static let cityNight = Color.indigo.opacity(0.3)
    /// ``cityNight`` with Increase Contrast.
    public static let cityNightIncreased = Color.indigo.opacity(0.7)
    /// The Clock face's second hand.
    public static let secondHand = Color.orange
    /// CPU time spent in user processes.
    public static let userLoad = Color.blue
    /// CPU time spent in the kernel.
    public static let systemLoad = Color.red
    /// Efficiency cores, next to performance cores drawn in ``capacity``.
    public static let efficiencyCores = Color.cyan
    /// The super cores of the M5 family, the fastest: one step further from cyan than ``capacity``.
    public static let superCores = Color.indigo
    /// Kinds of cores that are new to Gauge, one colour per kind in turn.
    public static let otherCores: [Color] = [.mint, .teal]
    /// A generic "how full" quantity, such as performance-core load or volume usage.
    public static let capacity = Color.blue
    /// Network download.
    public static let download = Color.blue
    /// Network upload.
    public static let upload = Color.red
    /// Memory used by apps.
    public static let memoryApp = Color.blue
    /// Memory in use as one line, in the history window.
    public static let memoryUsed = Color.green
    /// Battery charge.
    public static let battery = Color.green
    /// Disk reads.
    public static let diskRead = Color.green
    /// Temperatures.
    public static let temperature = Color.orange
    /// Disk writes.
    public static let diskWrite = Color.orange
    /// Wired memory.
    public static let memoryWired = Color.orange
    /// Compressed memory.
    public static let memoryCompressed = Color.purple
    /// CPU temperatures in the history window.
    public static let temperatureCPU = Color.blue
    /// GPU temperatures in the history window.
    public static let temperatureGPU = Color.purple
    /// SoC temperatures in the history window.
    public static let temperatureSoC = Color.teal
    /// Fans in the history window, one colour per fan in turn.
    public static let fans: [Color] = [.cyan, .mint, .indigo]
    /// Battery charge and discharge power in the history window.
    public static let batteryPower = Color.yellow
    /// The time Keep Awake has left.
    public static let keepAwake = Color.orange
    /// The 1, 5 and 15 minute load averages, in that order.
    public static let loadAverages: [Color] = [.blue, .purple, .teal]
    /// GPU utilisation, beside CPU load in ``userLoad``.
    public static let gpu = Color.purple

    private static func warmYellow(light: Double, dark: Double) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                var color = NSColor.systemYellow
                appearance.performAsCurrentDrawingAppearance {
                    color = NSColor.systemOrange.blended(withFraction: 0.5, of: .systemYellow) ?? color
                }
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return color.withAlphaComponent(isDark ? dark : light)
            })
    }
}
