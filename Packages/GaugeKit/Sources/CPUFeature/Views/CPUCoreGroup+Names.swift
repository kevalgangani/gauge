import Foundation
import SystemKit

/// What the kinds of cores are called. macOS names them only in English; a kind that is new to Gauge
/// keeps that name.
extension CPUCoreGroup {
    /// How many cores of the kind there are, for example "4 Efficiency".
    var countedName: LocalizedStringResource {
        let count = cores.count
        return switch kind {
        case .efficiency: LocalizedStringResource("\(count) Efficiency", bundle: .cpuFeature)
        case .performance: LocalizedStringResource("\(count) Performance", bundle: .cpuFeature)
        case .super: LocalizedStringResource("\(count) Super", bundle: .cpuFeature)
        case .other(let name): LocalizedStringResource("\(count) \(name)", bundle: .cpuFeature)
        case .unknown: LocalizedStringResource("\(count) cores", bundle: .cpuFeature)
        }
    }

    /// The kind with the number of its cores, for example "Efficiency, 4 cores".
    var title: LocalizedStringResource {
        let count = cores.count
        return switch kind {
        case .efficiency: LocalizedStringResource("Efficiency, \(count) cores", bundle: .cpuFeature)
        case .performance: LocalizedStringResource("Performance, \(count) cores", bundle: .cpuFeature)
        case .super: LocalizedStringResource("Super, \(count) cores", bundle: .cpuFeature)
        case .other(let name): LocalizedStringResource("\(name), \(count) cores", bundle: .cpuFeature)
        case .unknown: LocalizedStringResource("\(count) cores", bundle: .cpuFeature)
        }
    }

    /// What VoiceOver calls a core of the group, for example "Efficiency core 1".
    func name(of core: Core) -> LocalizedStringResource {
        switch kind {
        case .efficiency: LocalizedStringResource("Efficiency core \(core.number)", bundle: .cpuFeature)
        case .performance: LocalizedStringResource("Performance core \(core.number)", bundle: .cpuFeature)
        case .super: LocalizedStringResource("Super core \(core.number)", bundle: .cpuFeature)
        case .other(let name): LocalizedStringResource("\(name) core \(core.number)", bundle: .cpuFeature)
        case .unknown: LocalizedStringResource("Core \(core.number)", bundle: .cpuFeature)
        }
    }
}
